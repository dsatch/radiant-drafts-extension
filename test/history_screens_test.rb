require "test_helper"

# The screens for a page's history, and who can open them.
class HistoryScreensTest < ActionDispatch::IntegrationTest
  Version = RadiantDrafts::SavedVersion

  setup do
    @dean = user("dean", admin: true)
    @tom = user("tom", designer: true) # so not limited to a group's pages
    @home = page("Home", body: "Welcome")
    @page = page("Timber", parent: @home, body: "Old words", sidebar: "Side")
    sign_in(@tom)
  end

  def versions = Version.where(subject_id: @page.id).order(:id)
  def address(version = nil, **extra) = "/admin/pages/#{@page.id}/history#{"/#{version.id}" if version}#{"?#{extra.to_query}" if extra.any?}"

  def save_page(content, part = "body")
    fields = form("/admin/pages/#{@page.id}/edit")
    send_form(@page, fields.merge(part_field(fields, part) => content))
    assert_response :redirect
  end

  test "a save on the page's form, the link there, and the list" do
    save_page("New words")
    get "/admin/pages/#{@page.id}/edit"
    assert_select "#page_history", /Last saved by Tom/
    assert_select "#page_history a[href='#{address}']", "History (2)"

    get address
    assert_select "tbody tr", 2
    assert_select "tbody tr:first-child", /Tom.*body.*How it is now/m
    assert_select "tbody tr:last-child", /Not known.*New page/m
    assert_select "#moved", 0
  end

  test "a page that hasn't been saved since says so" do
    Version.delete_all
    get "/admin/pages/#{@page.id}/edit"
    assert_select "#page_history a", "History"
    get address
    assert_response :success
    assert_select "table", 0
    assert_match(/Nothing is kept yet/, response.body)
  end

  test "what one save changed, and how the page has changed since" do
    save_page("New words")
    save_page("Newest words")
    get address(versions.second)
    assert_select ".marked del", "Old"
    assert_select ".marked ins", "New"
    assert_select ".item", 1

    get address(versions.first, compare: "now")
    assert_select ".marked del", "Old"
    assert_select ".marked ins", "Newest"
    assert_select ".side", /Then.*Now/m
    assert_match(/Everything else is the same now/, response.body)

    get address(versions.last, compare: "now")
    assert_select "#nothing", /the same now/
  end

  test "the earliest that's kept has nothing before it" do
    save_page("New words")
    versions.first.delete
    get address(versions.first)
    assert_select "#nothing", /earliest/
  end

  test "a preview shows the page as it was, and can't run anything" do
    save_page("New words")
    layout = Layout.create!(name: "Plain", content: "<html><body><r:content /><r:content part='sidebar' /></body></html>")
    Page.where(id: @page.id).update_all(layout_id: layout.id)
    version = versions.first
    version.update!(contents: version.contents.merge("layout_id" => layout.id))
    get "/admin/pages/#{@page.id}/history/#{version.id}/preview"
    assert_response :success
    assert_match(/Old wordsSide/, response.body)
    assert_match(/sandbox/, response.headers["Content-Security-Policy"])
    assert_equal "New words", body(@page)
  end

  test "a preview of a page whose file and layout are gone" do
    file = asset("Plan")
    RadiantClipped::PageAttachment.create!(page_id: @page.id, asset_id: file.id)
    version = versions.last
    version.update!(contents: version.contents.merge("layout_id" => 999_999))
    file.destroy!
    get "/admin/pages/#{@page.id}/history/#{version.id}/preview"
    assert_response :success
    assert_no_match(/can't be previewed/, response.body)
    get address(version, compare: "now")
    assert_response :success
    assert_select ".marked", /deleted/
  end

  test "words in a version are shown as words" do
    save_page("<script>alert(1)</script>")
    get address(versions.last)
    assert_select ".marked ins", /<script>/
    assert_select ".items script", 0
  end

  test "an approved change links to the change, for those who can see it" do
    ann = user("ann", designer: true)
    change = change(@page, by: ann, body: "Ann's words")
    sign_in(@dean)
    approve(change)
    get address
    assert_select "tbody tr:first-child", /Ann, approved by Dean/
    assert_select "a[href='/admin/changes/#{change.id}']", "See the change"

    sign_in(@tom)
    get address
    assert_select "tbody tr:first-child", /Ann, approved by Dean/
    assert_select "a[href='/admin/changes/#{change.id}']", 0
  end

  test "somebody who has to ask can see it, and sending a change isn't a save" do
    asking("everybody")
    fields = form("/admin/pages/#{@page.id}/edit")
    assert_select "#page_history a"
    send_form(@page, fields.merge(part_field(fields, "body") => "Not yet"), drafts: "send")
    assert_equal 1, versions.count
    get address
    assert_response :success
    assert_no_match(/Not yet/, response.body)
  end

  test "it says when the page has changed without its history seeing" do
    save_page("New words")
    PagePart.where(page_id: @page.id, name: "body").update_all(content: "Straight in")
    get address
    assert_select "#moved"
    assert_select "tbody", text: /How it is now/, count: 0
  end

  test "a long history is in pages" do
    now = versions.first
    25.times { |i| Version.create!(now.attributes.except("id").merge("contents" => now.contents.merge("title" => "T#{i}"), "altered" => ["title"])) }
    get address
    assert_select "tbody tr", 20
    get address(page: 2)
    assert_select "tbody tr", 6
    get address(page: "-4x")
    assert_response :success
  end

  test "somebody limited to their group's pages sees only those pages' history" do
    lee = user("lee")
    group = RadiantReader::Group.create!(name: "North")
    RadiantReader::Reader.for_user(lee).groups << group
    north = page("North", parent: @home, body: "x")
    north.update!(owning_group: group)
    sign_in(lee)
    get "/admin/pages/#{north.id}/history"
    assert_select "tbody tr", 1
    get address
    assert_response :forbidden
    get address(versions.first)
    assert_response :forbidden
    get "/admin/pages/#{@page.id}/history/#{versions.first.id}/preview"
    assert_response :forbidden
  end

  test "a version is only found under its own page" do
    get "/admin/pages/#{@home.id}/history/#{versions.first.id}"
    assert_response :not_found
  end

  test "nobody who isn't signed in" do
    get "/admin/logout"
    reset!
    get address
    assert_response :redirect
    get "/admin/pages/#{@page.id}/history/#{versions.first.id}/preview"
    assert_response :redirect
  end
end
