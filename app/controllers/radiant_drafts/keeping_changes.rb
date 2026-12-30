module RadiantDrafts
  # What the forms for pages, layouts, snippets, stylesheets and scripts share
  # when they're used for a change instead of the live one.
  module KeepingChanges
    include Notices

    private

    def drafts_api_refused
      return if request.format.nil? || !%i[xml json].include?(request.format.symbol)

      Guard.refuse
    end

    # The one that's on the site, or nothing when the form is for a new one.
    def drafts_live = model.persisted? ? Change::KINDS.fetch(Change.kind_of(model)).constantize.find(model.id) : nil

    # The page as it is now, for a form that's just been opened, or as it was
    # when a form that's come back was.
    def drafts_base = @drafts_base ||= params[:drafts_base] || RadiantDrafts.sign(Snapshot.of(drafts_live))

    def find_change(id)
      raise ActiveRecord::RecordNotFound unless RadiantDrafts.approvals?

      change = Change.visible_to(current_user).find_by!(id: id, kind: Change.kind_of(model), subject_id: model.id)
      raise ActiveRecord::RecordNotFound unless change.editable_by?(current_user)

      change
    end

    def open_change
      @drafts_change = find_change(params[:change])
      merge = @drafts_change.merge
      @drafts_clashes = merge.clashes.map { [_1, merge.now(_1)] }
      drafts_base
      Snapshot.apply(model, merge.live, merge.result)
      take_out_removed
    end

    # Radiant's form shows a removed part as though it were still there.
    def take_out_removed
      @drafts_removed = Snapshot.record_kinds(model).values.to_h do |name|
        gone, kept = model.public_send(name).to_a.partition(&:marked_for_destruction?)
        model.association(name).target = kept
        [name, gone.select(&:persisted?)]
      end
    end

    def keep_change
      @drafts_change = find_change(params[:drafts_change]) if params[:drafts_change].present?
      base = RadiantDrafts.signed(params[:drafts_base]) or return refuse_change("lost_base")
      model.assign_attributes(SentPage.new(params[model_symbol], model, base).attributes)
      return refuse_change("off") unless RadiantDrafts.approvals? # turned off since the form was opened
      raise ActiveRecord::RecordInvalid, model unless model.valid?

      live, wanted = drafts_live, Snapshot.of(model)
      wanted = wanted.compact_blank if live.nil?
      return refuse_change("nothing_changed") if Merge.new(base: base, live: Snapshot.of(live), wanted: wanted).changed.empty?

      change = @drafts_change || Change.new(kind: Change.kind_of(model), subject: live, author: current_user, author_name: current_user.name)
      change.title = Change.name_for(model).truncate(255)
      sent_before = change.waiting?
      save_change(change, base, wanted)
      tell_approvers(change) if change.waiting? && !sent_before
      redirect_to admin_change_path(change), status: :see_other, notice: t("radiant_drafts.said.#{!change.by?(current_user) ? 'edited' : change.set_id ? 'in_set' : change.waiting? ? 'sent' : 'later'}")
    rescue ActiveRecord::RecordInvalid
      take_out_removed
      raise
    end

    def save_change(change, base, wanted)
      change.assign_attributes(base: base, wanted: wanted, held: nil)
      if change.new_record? || change.by?(current_user)
        change.note = params[:drafts_note].to_s.strip.presence
        # One in a set is sent, or taken back, with the rest of it.
        change.assign_attributes(params[:drafts] == "send" ? { state: "waiting", sent_at: Time.current } : { state: "later", sent_at: nil }) unless change.set_id
      else
        change.edited_by_name = current_user.name
      end
      # Whose words they are matters more when they aren't all an assistant's.
      change.edited_by_name = current_user.name if change.by_assistant?
      change.save!
    end

    def refuse_change(reason)
      take_out_removed
      flash.now[:error] = t("radiant_drafts.refused.#{reason}")
      render model.persisted? ? :edit : :new, status: :unprocessable_entity, formats: [:html]
    end
  end
end
