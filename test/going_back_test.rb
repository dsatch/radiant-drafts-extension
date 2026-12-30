require "test_helper"

# Going back to an earlier version of a page, deleting versions, and the
# settings for both.
class GoingBackTest < ActionDispatch::IntegrationTest
  Version = RadiantDrafts::SavedVersion

  setup do
    @dean = user("dean", admin: true)
    @tom = user("tom", designer: true) # so not limited to a group's pages
    @home = page("Home", body: "Welcome")
    @page = page("Timber", parent: @home, body: "Old words", sidebar: "Side", fields: { "Keywords" => "wood" })
    sign_in(@tom)
  end

  def versions = Version.where(subject_id: @page.id).order(:id)
  def address(version = nil, **extra) = "/admin/pages/#{@page.id}/history#{"/#{version.id}" if version}#{"?#{extra.to_query}" if extra.any?}"
  def editor(version, *items) = "/admin/pages/#{@page.id}/edit?#{{ version: version.id, items: items }.to_query}"
  def live = Page.find(@page.id)
  def rename_part(content, name = "body") = PagePart.find_by(page_id: @page.id, name: name).update!(content: content)
  def ticks = css_select("#put_back input[type=checkbox]").to_h { [_1["value"], _1["checked"].present?] }
  def settings(**given) = patch("/admin/changes/settings", params: { who_asks: "nobody", emails: "1", keep: "10" }.merge(given))
  def set(key, value) = Radiant::Config[key] = value

  test "the ticked parts are filled in, and nothing changes until it's saved" do
    rename_part("New words")
    rename_part("New side", "sidebar")
    live.update!(title: "Wood", slug: "wood")
    get address(versions.first, compare: "now")
    assert_equal({ "part:body" => true, "part:sidebar" => true, "title" => true, "slug" => false }, ticks)

    fields = form(editor(versions.first, "part:body", "title"))
    assert_select "#going_back", /Filled in.*title.*body|Filled in.*body.*title/
    assert_equal "Old words", fields[part_field(fields, "body")]
    assert_equal "New side", fields[part_field(fields, "sidebar")]
    assert_equal ["Timber", "wood"], fields.values_at("page[title]", "page[slug]")
    assert_equal ["Wood", "New words"], [live.title, body(@page)]

    count = versions.count
    send_form(@page, fields)
    assert_equal ["Timber", "wood", "Old words", "New side"], [live.title, live.slug, body(@page), body(@page, "sidebar")]
    assert_equal count + 1, versions.count
    assert_equal ["Tom", %w[part:body title]], [versions.last.user_name, versions.last.altered.sort]
  end

  test "a part and field added since are taken off, and ones removed since come back" do
    first = versions.first
    PagePart.find_by(page_id: @page.id, name: "sidebar").destroy!
    PagePart.create!(page_id: @page.id, name: "extra", content: "x")
    record = live
    record.fields.first.mark_for_destruction
    record.fields.build(name: "Description", content: "d")
    record.save!
    get address(first, compare: "now")
    assert_select "#put_back label", /extra.*takes it off/m
    send_form(@page, form(editor(first, *ticks.keys)))
    assert_equal %w[body sidebar], live.parts.map(&:name).sort
    assert_equal %w[Keywords], live.fields.map(&:name)
    assert_empty first.since(live).changed
  end

  test "files" do
    old, new = asset("Old plan"), asset("New plan")
    attach = ->(file) { RadiantClipped::PageAttachment.create!(page_id: @page.id, asset_id: file.id) }
    attach.call(old)
    first = versions.last
    RadiantClipped::PageAttachment.find_by(asset_id: old.id).destroy!
    attach.call(new)
    send_form(@page, form(editor(first, "files")))
    assert_equal [old.id], live.page_attachments.map(&:asset_id)
  end

  test "a layout, type or file that's gone isn't offered" do
    file = asset("Plan")
    RadiantClipped::PageAttachment.create!(page_id: @page.id, asset_id: file.id)
    version = versions.last
    version.update!(contents: version.contents.merge("layout_id" => 999_999, "class_name" => "GonePage"))
    file.destroy!
    rename_part("New words")
    get address(version, compare: "now")
    assert_equal ["part:body"], ticks.keys
    get editor(version, "class_name", "layout_id", "files")
    assert_redirected_to address(version, compare: "now")
  end

  test "a part with something an extension used to add" do
    version = versions.first
    contents = version.contents
    contents["part:body"] = contents["part:body"].merge("gone_column" => "x")
    version.update!(contents: contents)
    rename_part("New words")
    send_form(@page, form(editor(version, "part:body")))
    assert_equal "Old words", body(@page)
    get "/admin/pages/#{@page.id}/history/#{version.id}/preview"
    assert_no_match(/can't be previewed/, response.body)
  end

  test "nothing ticked, or something that isn't there" do
    rename_part("New words")
    get editor(versions.first)
    assert_redirected_to address(versions.first, compare: "now")
    get "/admin/pages/#{@page.id}/edit?version=#{versions.first.id}&items[a]=part:body"
    assert_response :redirect
    get "/admin/pages/#{@home.id}/edit?version=#{versions.first.id}&items[]=part:body"
    assert_redirected_to "/admin/pages" # as Radiant does for what it can\'t find
  end

  test "somebody who has to ask sends it for approval" do
    asking("everybody")
    rename_part("New words")
    fields = form(editor(versions.first, "part:body"))
    assert_select "#going_back", /send it for approval/
    count = versions.count
    send_form(@page, fields, drafts: "send")
    assert_equal ["New words", count], [body(@page), versions.count]
    assert_equal ["Old words"], [newest.wanted["part:body"]["content"]]
    send_form(@page, form(editor(versions.first, "part:body"))) # without a button, as Return does
    assert_equal "New words", body(@page)
  end

  test "somebody limited to their group's pages can't bring back a tag" do
    lee = user("lee")
    group = RadiantReader::Group.create!(name: "North")
    RadiantReader::Reader.for_user(lee).groups << group
    live.update!(owning_group: group)
    rename_part("Has <r:title />")
    version = versions.last
    rename_part("Plain")
    sign_in(lee)
    send_form(@page, form(editor(version, "part:body")))
    assert_equal "Plain", body(@page)
    send_form(@page, form(editor(versions.first, "part:body")))
    assert_equal "Old words", body(@page)
  end

  test "only administrators delete, and not the one that's on the page" do
    rename_part("Phone 555 0100")
    rename_part("No phone")
    phone = versions.second
    get address(phone)
    assert_select "#delete_version", 0
    delete address(phone)
    assert_response :forbidden
    delete address
    assert_response :forbidden
    assert_equal 3, versions.count

    sign_in(@dean)
    get address(versions.last)
    assert_select "#delete_version", 0
    delete address(versions.last)
    assert_equal 3, versions.count
    get address(phone)
    assert_select "#delete_version"
    delete address(phone)
    assert_redirected_to address
    assert_equal ["Old words", "No phone"], versions.map { _1.contents["part:body"]["content"] }
    assert_equal ["part:body"], versions.last.altered
    get address(versions.last)
    assert_no_match(/555/, response.body)
    assert_select ".marked del", /Old/
  end

  test "a version left the same as the one before says so" do
    rename_part("Mistake")
    rename_part("Old words")
    sign_in(@dean)
    delete address(versions.second)
    get address
    assert_select "tbody tr:first-child td", "Nothing"
  end

  test "deleting all of it takes decided changes too, and it begins again" do
    decided = change(@page, by: @tom, body: "Phone 555 0100")
    decided.approve(@dean, seen: decided.merge.fingerprint)
    waiting = change(@page, by: @tom, body: "Waiting")
    sign_in(@dean)
    get address
    assert_match(/One change to it/, css_select("#clear_history").first["onsubmit"])
    delete address
    assert_equal [[], [waiting.id]], [versions.to_a, RadiantDrafts::Change.ids]
    assert_equal "Phone 555 0100", body(@page)
    rename_part("After")
    assert_equal %w[began saved], versions.map(&:how)
  end

  test "the settings, and what they can be" do
    sign_in(@dean)
    settings(keep_history: "1", months: "0", least: "2", approvals: "1")
    assert_equal [true, 0, 2, true], [RadiantDrafts::History.on?, RadiantDrafts::History.months, RadiantDrafts::History.least, RadiantDrafts.approvals?]
    4.times { rename_part("Words #{_1}") }
    assert_equal 2, versions.count
    [{ least: "0" }, { months: "x" }, { months: "-1" }].each do |wrong|
      settings(keep_history: "1", months: "3", least: "10", approvals: "1", **wrong)
      assert_response :unprocessable_entity
    end
    assert_equal 2, RadiantDrafts::History.least
    settings # as a form from before would
    assert_equal [true, true], [RadiantDrafts::History.on?, RadiantDrafts.approvals?]
  end

  test "with history off nothing's kept or shown, and turning it on catches up" do
    set(RadiantDrafts::History::KEEPING, "false")
    rename_part("Unseen")
    assert_equal 1, versions.count
    get "/admin/pages/#{@page.id}/edit"
    assert_select "#page_history", 0
    get address
    assert_response :not_found
    get editor(versions.first, "part:body")
    assert_redirected_to "/admin/pages" # as Radiant does for what it can\'t find
    set(RadiantDrafts::History::KEEPING, "true")
    rename_part("Seen")
    assert_equal %w[saved elsewhere saved], versions.map(&:how)
  end

  test "history without approvals" do
    asking("everybody")
    set(RadiantDrafts::APPROVALS, "false")
    fields = form("/admin/pages/#{@page.id}/edit")
    assert_select "#drafts_buttons, #has_to_ask, input[name=drafts_base]", 0
    assert_select "#navigation", text: /Changes/, count: 0
    send_form(@page, fields.merge(part_field(fields, "body") => "Straight on"))
    assert_equal "Straight on", body(@page)
    fields = form(editor(versions.first, "part:body"))
    assert_select "#going_back", /then save/
    send_form(@page, fields)
    assert_equal "Old words", body(@page)
    get "/admin/changes"
    assert_redirected_to "/admin/pages"

    sign_in(@dean)
    get "/admin/changes/settings"
    assert_response :success
    assert_select "#navigation .current", "Settings"
    assert_select "#secondary_navigation a.current", "Page history"
    get "/admin/users/#{@tom.id}/edit"
    assert_select "#user_approves_changes", 0
    assert_not RadiantAssistant.suggestions_possible?
    set(RadiantDrafts::APPROVALS, "true")
    assert RadiantAssistant.suggestions_possible?
    get "/admin/pages"
    assert_select "#navigation", /Changes/
    assert_select "#secondary_navigation", text: /Page history/, count: 0
  end

  test "a form opened before approvals were turned off doesn't save the page by surprise" do
    fields = form("/admin/pages/#{@page.id}/edit")
    set(RadiantDrafts::APPROVALS, "false")
    send_form(@page, fields.merge(part_field(fields, "body") => "For approval"), drafts: "send")
    assert_response :unprocessable_entity
    assert_match(/For approval/, response.body)
    assert_equal "Old words", body(@page)
    assert_empty RadiantDrafts::Change.all
  end

  test "approvals can't be turned off while a change is waiting" do
    change = change(@page, by: @tom, body: "Waiting")
    sign_in(@dean)
    settings(approvals: "0")
    assert_response :unprocessable_entity
    assert_match(/Decide those first/, response.body)
    assert RadiantDrafts.approvals?
    change.update!(state: "later")
    settings(approvals: "0")
    assert_not RadiantDrafts.approvals?
    get "/admin/pages/#{@page.id}/edit?change=#{change.id}"
    assert_redirected_to "/admin/pages" # as Radiant does for what it can\'t find
  end
end
