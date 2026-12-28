module RadiantDrafts
  # Radiant's page form, when it's used for a change instead of the live page.
  # The change comes to the page's own address, so whatever limits who may
  # edit the page limits this too.
  #
  # Prepended to Admin::PagesController.
  module ChangesToPages
    extend ActiveSupport::Concern

    prepended { helper_method :drafts_base }

    def edit
      open_change if params[:change]
      super
    end

    # A form that has a change open never saves the live page, whichever button
    # was pressed.
    def update
      return super unless params[:drafts].present? || params[:drafts_change].present?

      keep_change
    end

    private

    # The page as it is now, for a form that's just been opened, or as it was
    # when a form that's come back was.
    def drafts_base = @drafts_base ||= params[:drafts_base] || RadiantDrafts.sign(Snapshot.of(::Page.find(model.id)))

    def find_change(id)
      change = Change.visible_to(current_user).find_by!(id: id, page_id: model.id)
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
      @drafts_removed = Snapshot::RECORDS.values.to_h do |name|
        gone, kept = model.public_send(name).to_a.partition(&:marked_for_destruction?)
        model.association(name).target = kept
        [name, gone.select(&:persisted?)]
      end
    end

    def keep_change
      @drafts_change = find_change(params[:drafts_change]) if params[:drafts_change].present?
      base = RadiantDrafts.signed(params[:drafts_base]) or return refuse_change("lost_base")
      model.assign_attributes(SentPage.new(params[:page], model, base).attributes)
      raise ActiveRecord::RecordInvalid, model unless model.valid?

      wanted = Snapshot.of(model)
      live = Snapshot.of(::Page.find(model.id))
      return refuse_change("nothing_changed") if Merge.new(base: base, live: live, wanted: wanted).changed.empty?

      change = @drafts_change || Change.new(page: ::Page.find(model.id), author: current_user, author_name: current_user.name)
      save_change(change, base, wanted)
      redirect_to admin_change_path(change), status: :see_other, notice: t("radiant_drafts.said.#{!change.by?(current_user) ? 'edited' : change.waiting? ? 'sent' : 'later'}")
    rescue ActiveRecord::RecordInvalid
      take_out_removed
      raise
    end

    def save_change(change, base, wanted)
      change.assign_attributes(base: base, wanted: wanted)
      if change.new_record? || change.by?(current_user)
        change.note = params[:drafts_note].to_s.strip.presence
        change.state = params[:drafts] == "send" ? "waiting" : "later"
        change.sent_at = change.waiting? ? Time.current : nil
      else
        change.edited_by_name = current_user.name
      end
      change.save!
    end

    def refuse_change(reason)
      take_out_removed
      flash.now[:error] = t("radiant_drafts.refused.#{reason}")
      render :edit, status: :unprocessable_entity, formats: [:html]
    end
  end
end
