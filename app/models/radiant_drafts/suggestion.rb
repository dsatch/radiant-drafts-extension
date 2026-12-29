module RadiantDrafts
  # One change that an assistant suggests. It has the limits of the person
  # whose assistant it is, as though they'd used the page's form, and some of
  # its own: it can't touch what assistants aren't shown, or say who may edit
  # a page.
  class Suggestion
    WHOLE = 20_000 # characters: the most of a part that an assistant is shown at once

    def initialize(input, context)
      @input, @context = JSON.parse(input.to_json).with_indifferent_access, context
    end

    def change
      made = prepared do
        page = visible(@input[:page], "The page")
        refuse("The page has changed since you read it, or that isn't the version you were given. Read it again.") unless @input[:version].to_s == RadiantAssistant::PageText.version(page)
        refuse("You've already suggested a change to that page, and it's waiting: suggestion #{waiting.about(page).pick(:id)}. Withdraw it first if this one takes its place.") if waiting.about(page).exists?

        base = Snapshot.of(page)
        details(page)
        Array(@input[:edits]).each { edit_part(page, _1) }
        write(page)
        [page, base]
      end
      keep(*made)
    end

    def page
      made = prepared do
        above = visible(@input[:below], "The page above")
        refuse("That page doesn't take ordinary pages below it.") unless takes_pages?(above)

        page = ::Page.new_with_defaults
        page.parts = [] # the usual ones, which would be empty
        page.parent = above
        page.status_id = Status[:published].id
        page.slug = text(:title).parameterize.first(100) if @input[:slug].blank?
        page.breadcrumb = text(:title).first(160) if @input[:breadcrumb].blank?
        details(page)
        write(page)
        refuse("Another page under that one has the address #{page.slug}. Give a different slug.") if ::Page.exists?(parent_id: above.id, slug: page.slug)
        [page, {}]
      end
      keep(*made)
    end

    private

    # Everything up to here only reads.
    def prepared(&) = ActiveRecord::Base.while_preventing_writes(&)

    def refuse(message) = @context.refuse(message)
    def text(name) = @input[name].to_s.gsub("\r\n", "\n").strip
    def waiting = Suggestions.of(@context).waiting

    # One that assistants are shown, and that this person can edit.
    def visible(wanted, what)
      found = @context.pages.find_page(wanted) or refuse("#{what} isn't at #{wanted}, or you may not see it.")
      page = ::Page.find(found.id)
      refuse("Stylesheets and scripts can't be changed this way.") if Snapshot.sheet?(page)
      refuse("The person you're helping can't edit that page.") unless RadiantDrafts.can_edit?(@context.user, page)
      page
    end

    def takes_pages?(above)
      allowed = above.allowed_children_cache.to_s.split(",")
      allowed.empty? || allowed.include?("Page")
    end

    def details(page)
      %i[title breadcrumb slug].each { |name| page[name] = text(name) if @input[name].present? }
    end

    def edit_part(page, edit)
      part = find(page.parts, edit[:part]) or refuse("The page has no part called #{edit[:part]}.")
      shown!(part.name)
      content, find = part.content.to_s.gsub("\r\n", "\n"), edit[:find].to_s.gsub("\r\n", "\n")
      times = find.empty? ? 0 : content.scan(find).size
      refuse("The words to find have to be in #{part.name} once, and they're there #{times} times: #{find.truncate(80)}") unless times == 1

      part.content = content.sub(find) { edit[:with].to_s }
    end

    def write(page)
      once!(@input[:parts])
      once!(@input[:fields])
      Array(@input[:parts]).each { write_part(page, _1) }
      Array(@input[:fields]).each do |field|
        refuse("#{field[:name]} says who may edit a page, so only a person can change it.") if access_field?(field[:name])
        (find(page.fields, field[:name]) || page.fields.build(name: field[:name].to_s.strip)).content = field[:text].to_s
      end
    end

    def write_part(page, given)
      shown!(given[:name])
      part = find(page.parts, given[:name]) || page.parts.build(name: given[:name].to_s.strip, filter_id: nil)
      refuse("#{part.name} is too long to replace whole. Use edits.") if part.persisted? && part.content.to_s.length > WHOLE

      part.content = given[:text].to_s
      # An existing part keeps the filter it has.
      part.filter_id = filter(given[:filter]) if given.key?(:filter) || part.new_record?
    end

    def filter(name)
      return if name.blank?

      TextFilter.descendants_names.find { _1.casecmp?(name.to_s.strip) } or refuse("There's no text filter called #{name}. There are: #{TextFilter.descendants_names.join(', ')}.")
    end

    def find(records, name) = records.to_a.find { _1.name.to_s.casecmp?(name.to_s.strip) }

    def once!(given)
      names = Array(given).map { _1[:name].to_s.strip.downcase }
      refuse("Every part and field needs a name.") if names.any?(&:empty?)
      refuse("Give each part and field only once.") if names.uniq.size < names.size
    end

    # Such as who a form is emailed to.
    def shown!(part) = (refuse("Assistants aren't shown #{part}, so only a person can change it.") if RadiantAssistant::PageText.private_part?(part.to_s.strip))

    # The membership manager's fields that say who a group's admins are.
    def access_field?(name) = !!"RadiantMembershipManager::Admin::AccessFieldLimits".safe_constantize&.access_field?(name)

    def keep(page, base)
      wanted = Snapshot.of(page)
      wanted = wanted.compact_blank if base.empty?
      merge = Merge.new(base: base, live: base, wanted: wanted)
      refuse("That's the same as the page is now.") if merge.changed.empty?
      check_tags(page, base, merge)
      check(page)
      # One at a time, so that two at once can't go over the limit.
      made = @context.connection.with_lock do
        most = RadiantDrafts.most_waiting
        refuse("You already have #{most} suggestions waiting, which is the most this site allows. Ask for those to be decided, or withdraw one.") if waiting.count >= most

        Change.create!(kind: "page", subject: (page if page.persisted?), title: page.title.truncate(255), author: @context.user, author_name: @context.made_by.truncate(200),
                       assistant_id: @context.connection.id, base: base, wanted: wanted, note: reason, state: "waiting", sent_at: Time.current)
      end
      { suggestion: made.id, state: "Waiting for a person to approve it. The site hasn't changed.",
        where_they_decide: Rails.application.routes.url_helpers.admin_change_path(made) }
    end

    def reason = text(:reason).presence&.truncate(2000) || refuse("Say what the change does and why.")

    # As the page's form would, with what limited users can't do.
    def check(page)
      reason
      page.fix_radius_tags! if RadiantDrafts.limited?(@context.user)
      ActiveRecord::Base.while_preventing_writes { page.valid? } or refuse("The page can't be saved like that: #{page.errors.full_messages.to_sentence}")
    end

    # Mistakes that were there already aren't its doing.
    def check_tags(page, base, merge)
      problems = merge.changed.grep(/\Apart:/).flat_map do |key|
        now, before = [merge.wanted(key), base[key]].map { |part| mistakes(part && part["content"], page.class) }
        before.each { |message| now.delete_at(now.index(message)) if now.include?(message) }
        now.map { "#{merge.wanted(key)['name']}: #{_1}" }
      end
      refuse("Nothing was suggested, as there are mistakes in the tags. #{problems.first(10).join(' ')}") if problems.any?
    end

    def mistakes(text, type) = text ? RadiantAssistant::TagCheck.problems(text, page_type: type).map(&:message) : []
  end
end
