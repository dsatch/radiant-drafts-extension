require "test_helper"

# Somebody who has to ask, and the ways they might change the site without.
class AskingTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @dana = user("admin", admin: true), user("dana", designer: true)
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "First Sunday.", fields: { Keywords: "trees" })
    @file = asset("Map")
    @walk.page_attachments.create!(asset: @file)
    @at = "/admin/pages/#{@walk.id}"
    asking "everybody"
    @was = site
    sign_in @dana
  end

  # Everything that could change on the site.
  def site
    [Page, PagePart, PageField, Layout, Snippet, RadiantClipped::PageAttachment, RadiantReader::Permission].map { |model| model.unscoped.order(:id).map { _1.attributes.except("updated_at") } } +
      [RadiantClipped::Asset.order(:id).pluck(:id, :title, :asset_file_name)]
  end

  def refused(what = nil)
    assert_includes [302, 303, 403], response.status, what
    assert_equal @was, site, what
    message = response.status == 403 ? response.body : flash[:error]
    assert_predicate message, :present?, what
  end

  def draft(title, by: @dana, **options)
    page(title, parent: @home, status: 1, published_at: nil, body: "Not yet", **options).tap { _1.update_columns(created_by_id: by.id) }
  end

  test "a live page's form only sends changes, whatever is pressed" do
    fields = form("#{@at}/edit")
    assert_select "#has_to_ask"
    assert_match(/buttons:not\(.drafts\)/, css_select("form#edit_page").first.to_s)
    send_form @walk, fields.merge("page[title]" => "Tree walk"), commit: "Save Changes"
    assert_equal ["later", ["title"]], [newest.state, newest.merge.changed]
    assert_equal @was, site
    send_form @walk, fields.merge("page[title]" => "Tree walk", "page[group_ids][]" => ""), drafts: "send"
    assert_equal "waiting", newest.state
    assert_equal @was, site
  end

  test "live pages can't be changed by other addresses" do
    part, field = @walk.parts.first, @walk.fields.first
    patch @at, params: { page: { title: "Mine" } }
    assert_response :unprocessable_entity
    assert_equal @was, site
    tries = {
      "json" => -> { patch "#{@at}.json", params: { page: { title: "Mine" } } },
      "part" => -> { patch "/admin/page_parts/#{part.id}", params: { page_part: { content: "Mine" } } },
      "part removed" => -> { delete "/admin/page_parts/#{part.id}" },
      "field" => -> { patch "/admin/page_fields/#{field.id}", params: { page_field: { content: "Mine" } } },
      "field removed" => -> { delete "/admin/page_fields/#{field.id}" },
      "page removed" => -> { delete @at },
      "home removed" => -> { delete "/admin/pages/#{@home.id}" },
      "moved" => -> { patch "#{@at}/position", params: { parent_id: page_under_home } },
      "dragged" => -> { patch "#{@at}/position", params: { parent_id: page_under_home }, headers: { "X-Requested-With" => "XMLHttpRequest" } },
      "who can see it" => -> { post "/admin/readers/permissions/toggle", params: { page_id: @walk.id, group_id: group.id } },
      "opened to everybody" => -> { post "/admin/readers/permissions/toggle", params: { page_id: @private.id, group_id: group.id } },
      "group removed" => -> { delete "/admin/readers/groups/#{group.id}" }
    }
    tries.each do |what, try|
      page_under_home
      @private ||= page("Private", parent: @home, body: "Secret").tap { _1.update!(group_ids: [group.id]) }
      @was = site
      try.call
      refused what
      assert RadiantReader::Group.exists?(group.id)
    end
  end

  def page_under_home = (@under ||= page("Under", parent: @home)).id
  def group = @group ||= RadiantReader::Group.create!(name: "Members")

  test "find and replace, and copying" do
    get "/admin/search", params: { query: "First", include_page_part_contents: "on" }
    results = css_select("input[name='results[]']").map { _1["value"] }
    assert_predicate results, :any?
    post "/admin/search", params: { query: "First", include_page_part_contents: "on", replace: "Third", results: results }
    refused "find and replace"

    post "#{@at}/copy", params: { parent_id: @home.id, scope: "page", status_id: 100 }
    copy = Page.order(:id).last
    assert_equal ["walk-copy-1", 1, nil, [@file.id]], [copy.slug, copy.status_id, copy.published_at, copy.asset_ids]
  end

  test "layouts, snippets and files used on the site" do
    layout, snippet = Layout.create!(name: "Main", content: "x"), Snippet.create!(name: "menu", content: "x")
    @was = site
    { "layout" => -> { patch "/admin/layouts/#{layout.id}", params: { layout: { content: "Mine" } } },
      "new layout" => -> { post "/admin/layouts", params: { layout: { name: "Mine" } } },
      "layout removed" => -> { delete "/admin/layouts/#{layout.id}" },
      "snippet" => -> { patch "/admin/snippets/#{snippet.id}", params: { snippet: { content: "Mine" } } },
      "snippet removed" => -> { delete "/admin/snippets/#{snippet.id}" },
      "file" => -> { patch "/admin/assets/#{@file.id}", params: { asset: { title: "Mine" } } },
      "file removed" => -> { delete "/admin/assets/#{@file.id}" } }.each do |what, try|
      try.call
      if response.status == 422
        assert_equal @was, site, what
        assert_select "#error", /couldn't be kept/
      else
        refused what
      end
    end
    %W[/admin/layouts/#{layout.id}/edit /admin/snippets/#{snippet.id}/edit].each do |address|
      get address
      assert_select "#has_to_ask", /have to be approved/, address
    end
  end

  test "their own files are theirs until they're on the site" do
    post "/admin/assets", params: { asset: { title: "Mine", files: [Rack::Test::UploadedFile.new(StringIO.new("words"), "text/plain", original_filename: "mine.txt")] } }
    mine = RadiantClipped::Asset.order(:id).last
    assert_equal @dana.id, mine.created_by_id
    patch "/admin/assets/#{mine.id}", params: { asset: { title: "Better" } }
    assert_equal "Better", mine.reload.title
    @walk.page_attachments.create!(asset: mine)
    @was = site
    delete "/admin/assets/#{mine.id}"
    refused
  end

  test "a new page starts as a draft, and goes on the site when it's approved" do
    post "/admin/pages/#{@home.id}/children", params: { page: { title: "Picnic", slug: "picnic", breadcrumb: "Picnic", status_id: 100, parent_id: @home.id, parts_attributes: { "0" => { name: "body", content: "Food" } } } }
    picnic = Page.find_by!(slug: "picnic")
    assert_match(%r{/#{picnic.id}/edit\z}, response.location)
    assert_match(/Saved as a draft/, flash[:notice])
    assert_equal [1, nil, @dana.id], [picnic.status_id, picnic.published_at, picnic.created_by_id]
    fields = form("/admin/pages/#{picnic.id}/edit")
    assert_select "#has_to_ask", 0
    send_form picnic, fields.merge("page[title]" => "Big picnic"), commit: "Save Changes"
    assert_equal "Big picnic", picnic.reload.title

    # Not by its own status.
    fields = form("/admin/pages/#{picnic.id}/edit").merge("page[status_id]" => "100", "page[breadcrumb]" => "Kept")
    send_form picnic, fields, commit: "Save Changes"
    assert_response :unprocessable_entity
    assert_select "#error", /has to be approved/
    assert_select "input[name='page[breadcrumb]'][value=Kept]"
    patch "/admin/pages/#{picnic.id}.json", params: { page: { status_id: 100 } }
    assert_equal 1, picnic.reload.status_id

    send_form picnic, fields, drafts: "send"
    assert_equal 1, picnic.reload.status_id
    sign_in @admin
    approve newest
    assert_equal [100, "Kept"], picnic.reload.then { [_1.status_id, _1.breadcrumb] }
    get "/picnic"
    assert_response :success
  end

  test "they can move and delete only their own pages that were never on the site" do
    mine, theirs = draft("Mine"), draft("Theirs", by: @admin)
    taken_off = draft("Was live").tap { _1.update_columns(published_at: 1.year.ago) }
    parent = draft("Parent")
    live_below = page("Live", parent: parent, body: "x")
    patch "/admin/pages/#{mine.id}/position", params: { parent_id: @walk.id }
    assert_equal @walk.id, mine.reload.parent_id
    @was = site
    [theirs, taken_off, parent].each do |page|
      delete "/admin/pages/#{page.id}"
      refused page.title
    end
    # Nor by saying it's theirs first.
    patch "/admin/pages/#{theirs.id}", params: { page: { created_by_id: @dana.id, title: "Renamed" } }
    patch "/admin/pages/#{taken_off.id}", params: { page: { published_at: "", title: "Renamed too" } }
    assert_equal [["Renamed", @admin.id], ["Renamed too", @dana.id]], [theirs, taken_off].map { _1.reload.then { |page| [page.title, page.created_by_id] } }
    @was = site
    [theirs, taken_off].each { |page| delete("/admin/pages/#{page.id}") && refused(page.title) }
    assert live_below.reload
    delete "/admin/pages/#{mine.id}"
    assert_not Page.exists?(mine.id)
  end

  test "a draft page can't reach a live one's parts, files or children" do
    mine = draft("Mine")
    @was = site
    { part_ids: @walk.part_ids, field_ids: @walk.field_ids, child_ids: [@walk.id], page_attachment_ids: @walk.page_attachment_ids }.each do |name, ids|
      patch "/admin/pages/#{mine.id}", params: { page: { name => ids } }
      refused name
    end
    patch "/admin/page_parts/#{mine.parts.first.id}", params: { page_part: { page_id: @walk.id, content: "Mine" } }
    refused "part moved onto it"
  end

  test "a refusal isn't logged as an error" do
    seen = []
    ActiveSupport::Notifications.subscribed(->(*, details) { seen << details.values_at(:status, :exception) }, "process_action.action_controller") { delete @at }
    assert_equal [[303, nil]], seen
  end

  test "who has to ask" do
    ordinary, ticked = user("lee"), user("tia", designer: true, approves_changes: true)
    asks = ->(who) { asking(who) && [@admin, ticked, @dana, ordinary].map { RadiantDrafts.asks?(_1) } }
    assert_equal [false, false, false, false], asks["nobody"]
    assert_equal [false, false, false, true], asks["limited"]
    assert_equal [false, false, true, true], asks["everybody"]
    assert_equal "nobody", asking("rubbish") && RadiantDrafts.who_asks

    asking "limited"
    send_form @walk, form("#{@at}/edit").merge("page[title]" => "By a designer"), commit: "Save Changes"
    assert_equal "By a designer", @walk.reload.title
    asking "everybody"
    sign_in ticked
    send_form @walk, form("#{@at}/edit").merge("page[title]" => "By an approver"), commit: "Save Changes"
    assert_equal "By an approver", @walk.reload.title
  end

  test "the site's own pages, and other people's requests, aren't affected" do
    due = page("Due", parent: @home, body: "Now")
    due.update_columns(status_id: 90, published_at: 1.minute.ago)
    get "/" # publishes what's due, as anybody who visits does
    assert_equal 100, due.reload.status_id
    assert_nil RadiantDrafts::Current.asker
  end

  test "the records themselves refuse, whatever screen it is" do
    access = group.permissions.create!(permitted: @walk)
    mine, loose = draft("Mine"), asset("Linked in the words, not attached")
    @was = site
    [-> { access.destroy }, -> { group.permissions.create!(permitted: @home) }, -> { mine.update!(status_id: 100) }, -> { mine.update!(status_id: 101) },
     -> { loose.destroy }].each do |try|
      RadiantDrafts::Current.set(asker: @dana) { assert_raises(RadiantDrafts::Guard::Refused) { try.call } }
      assert_equal @was, site
    end
  end

  test "files are part of a change" do
    two = asset("Photo")
    sign_in @admin
    get "/admin/page_attachments/new", params: { asset_id: two.id }
    sign_in @dana
    fields = form("#{@at}/edit")
    kept = fields.keys.grep(/page_attachments_attributes/).find { _1.end_with?("[position]") }
    fields[kept] = "2"
    send_form @walk, fields.merge("page[page_attachments_attributes][new][asset_id]" => two.id, "page[page_attachments_attributes][new][position]" => "1"), drafts: "send"
    made = newest
    assert_equal [["files"], [two.id, @file.id]], [made.merge.changed, made.wanted["files"]]
    assert_equal [@file.id], @walk.reload.asset_ids

    # A file on another page can't be taken from it.
    other = page("Other", parent: @home, body: "x").page_attachments.create!(asset: two)
    send_form @walk, fields.merge("page[page_attachments_attributes][x][id]" => other.id, "page[page_attachments_attributes][x][asset_id]" => two.id), drafts: "send"
    assert_equal [@file.id, two.id], newest.wanted["files"]
    assert_equal other.page_id, other.reload.page_id

    # The form has them as the change does.
    get "#{@at}/edit?change=#{made.id}"
    assert_equal [two, @file].map { _1.id.to_s }, css_select("#attachment_fields li").map { _1["data-attachment"] }
    send_form @walk, form("#{@at}/edit?change=#{made.id}"), drafts: "send"
    assert_equal [two.id, @file.id], made.reload.wanted["files"]

    sign_in @admin
    get "/admin/changes/#{made.id}"
    assert_select ".marked ins", /Photo \(photo.txt\)/
    made.update!(wanted: made.wanted.merge("part:body" => { "name" => "body", "filter_id" => nil, "content" => "Files: <r:assets:each><r:asset:title /> </r:assets:each>" }))
    get "/admin/changes/#{made.id}/preview"
    assert_match(/Files: Photo Map/, response.body)
    assert_equal [@file.id], @walk.reload.asset_ids
    approve made
    assert_equal [two.id, @file.id], @walk.reload.asset_ids
    get "/admin/changes/#{made.id}/undo"
    put "/admin/changes/#{made.id}/undo", params: { seen: seen }
    assert_equal [@file.id], @walk.reload.asset_ids
  end
end
