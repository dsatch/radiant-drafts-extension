require "test_helper"

# Bringing back pages that were deleted.
class DeletedPagesTest < ActionDispatch::IntegrationTest
  Deleted = RadiantDrafts::DeletedPage
  Version = RadiantDrafts::SavedVersion

  setup do
    @dean, @dana = user("dean", admin: true), user("dana", designer: true)
    @layout = Layout.create!(name: "Main", content: "<r:content />")
    @home = page("Home", body: "Welcome")
    @news = page("News", parent: @home, body: "All news", sidebar: "Beside", fields: { "Keywords" => "trees" }).tap { _1.update!(layout: @layout) }
    @other = page("Other", parent: @home, body: "x")
    @last = page("Last", parent: @home, body: "x")
    @one = page("One", parent: @news, body: "First")
    @two = page("Two", parent: @news, body: "Second")
    @deep = page("Deep", parent: @one, body: "Deepest", status: 1, published_at: nil)
    sign_in(@dean)
  end

  def deleted(page) = Deleted.find_by(page_id: page.id)
  def bring_back(page) = put("/admin/changes/deleted/#{deleted(page).id}/bring_back")
  def words = css_select("#notice, #error").text.squish

  test "a page comes back as it was, with those below it, but as a draft" do
    before = [@news, @one, @two, @deep].to_h { [_1.id, snapshot(_1)] }
    order = Page.where(parent_id: @home.id).order(:position).ids
    created = @news.reload.created_at
    delete "/admin/pages/#{@news.id}"
    assert_not Page.exists?(title: %w[News One Two Deep])
    assert_equal [[@news.id, nil, "Dean"]], Deleted.tops.map { [_1.page_id, _1.top_id, _1.user_name] }
    assert_equal 3, deleted(@news).below.count

    get "/admin/changes/deleted"
    assert_select "tbody tr", 1
    assert_select "tbody tr", /News.*\/news\/.*With 3 pages below it.*Deep.*Dean/m
    bring_back(@news)
    assert_redirected_to "/admin/pages/#{@news.id}/edit"
    follow_redirect!
    assert_match(/4 in all/, words)

    before.each do |id, snapshot|
      now = snapshot(Page.find(id))
      assert_equal 1, now["status_id"]
      assert_equal snapshot.except("status_id"), now.except("status_id"), id
    end
    assert_equal order, Page.where(parent_id: @home.id).order(:position).ids
    assert_equal [@one.id, @two.id], Page.where(parent_id: @news.id).order(:position).ids
    assert_equal @one.id, Page.find(@deep.id).parent_id
    assert_equal created, Page.find(@news.id).created_at
    assert_equal 0, Deleted.count
    get "/news/"
    assert_response :not_found
  end

  test "its history goes on" do
    @one.reload.update!(title: "Changed")
    count = Version.about(@one).count
    delete_page(@one)
    assert_equal count, Version.about(@one).count
    bring_back(@one)
    last = Version.about(@one).newest.first
    assert_equal ["restored", "Dean", ["status_id"], count + 1], [last.how, last.user_name, last.altered, Version.about(@one).count]
    get "/admin/pages/#{@one.id}/history"
    assert_select "tbody tr:first-child", /Dean, by bringing it back/
  end

  test "a page from before the site kept histories has one when it comes back" do
    Version.about(@one).delete_all
    delete_page(@one)
    bring_back(@one)
    assert_equal [["began", nil], ["restored", ["status_id"]]], Version.about(@one).order(:id).map { [_1.how, _1.altered] }
  end

  test "groups that are still there limit it again, and it says which have gone" do
    committee, past = %w[Committee Past].map { RadiantReader::Group.create!(name: _1) }
    @two.reload.groups = [committee, past]
    delete_page(@two)
    past.destroy!
    bring_back(@two)
    follow_redirect!
    assert_equal ["Committee"], Page.find(@two.id).groups.map(&:name)
    assert_match(/The group Past has gone/, words)
  end

  test "its files come back, but not one that has gone" do
    kept, gone = asset("Kept"), asset("Gone")
    [kept, gone].each { |file| @two.reload.page_attachments.create!(asset: file) }
    delete_page(@two)
    gone.destroy!
    bring_back(@two)
    assert_equal [kept.id], Page.find(@two.id).page_attachments.map(&:asset_id)
  end

  test "a page below one that's deleted later needs that back first" do
    delete_page(@one)
    delete_page(@news)
    assert_equal 2, Deleted.tops.count
    bring_back(@one)
    follow_redirect!
    assert_match(/“News”, is deleted too/, words)
    bring_back(@news)
    bring_back(@one)
    assert_equal [@news.id, @one.id], [Page.find(@one.id).parent_id, Page.find(@deep.id).parent_id]
    assert_equal [@one.id, @two.id], Page.where(parent_id: @news.id).order(:position).ids
  end

  test "it goes below the home page if the page above has gone for good" do
    delete_page(@one)
    delete_page(@news)
    deleted(@news).delete_for_good
    bring_back(@one)
    follow_redirect!
    assert_equal @home.id, Page.find(@one.id).parent_id
    assert_match(/now below “Home”/, words)
  end

  test "it has a new address if its own is taken, and its number too" do
    delete_page(@two)
    page("Two", parent: @news, body: "Another")
    bring_back(@two)
    follow_redirect!
    assert_equal "two-2", Page.find(@two.id).slug
    assert_match(/has a new one/, words)

    delete_page(@last)
    taken = Page.new(title: "Taken", slug: "taken", breadcrumb: "Taken", parent_id: @home.id, status_id: 1).tap { _1.id = @last.id; _1.save! }
    assert_equal [nil], Version.about(taken).map(&:altered), "not the deleted page's history"
    assert_difference("Page.count") { bring_back(@last) }
    assert_equal %w[Taken Last], Page.where(title: %w[Taken Last]).order(:id).map(&:title)
  end

  test "a layout or page type that has gone is left off" do
    delete_page(@news)
    @layout.reload.destroy!
    row = deleted(@news)
    row.update!(contents: row.contents.deep_merge("items" => { "class_name" => "GonePage" }, "page" => { "gone" => 1 }))
    bring_back(@news)
    back = Page.find(@news.id)
    assert_equal [Page, nil], [back.class, back.layout_id]
  end

  test "a page type comes back" do
    lost = FileNotFoundPage.create!(title: "Lost", slug: "lost", breadcrumb: "Lost", parent_id: @home.id, status_id: 100)
    delete_page(lost)
    bring_back(lost)
    assert_instance_of FileNotFoundPage, Page.find(lost.id)
  end

  test "the whole site can come back" do
    delete_page(@home)
    assert_equal 0, Page.count
    bring_back(@home)
    assert_equal ["/", 7], [Page.find(@home.id).slug, Page.count]
  end

  test "kept for as long as versions are, then gone with its history" do
    delete_page(@news)
    travel 4.months do
      page("New", parent: @home, body: "x")
      assert_equal 0, Deleted.count
      assert_empty Version.where(kind: "page", subject_id: [@news, @one, @two, @deep].map(&:id))
    end
  end

  test "one can be deleted for good" do
    delete_page(@news)
    delete "/admin/changes/deleted/#{deleted(@news).id}"
    assert_redirected_to "/admin/changes/deleted"
    assert_equal [0, 0], [Deleted.count, Version.where(kind: "page", subject_id: [@news, @one].map(&:id)).count]
    assert Version.about(@other).exists?
  end

  test "nothing's kept with history off, or for no months" do
    Radiant::Config[RadiantDrafts::History::MONTHS] = "0"
    delete_page(@one)
    Radiant::Config[RadiantDrafts::History::MONTHS] = "3"
    Radiant::Config[RadiantDrafts::History::KEEPING] = "false"
    delete_page(@two)
    assert_equal [0, 0], [Deleted.count, Version.where(kind: "page", subject_id: [@one, @two].map(&:id)).count]
    get "/admin/changes/deleted"
    assert_response :not_found
  end

  test "stylesheets, and a deletion that fails, aren't kept" do
    StylesheetPage.create_root
    sheet = StylesheetPage.new_with_defaults.tap { _1.slug = "a.css"; _1.save! }
    sheet.destroy!
    Page.transaction { Page.find(@one.id).destroy!; raise ActiveRecord::Rollback }
    assert_equal 0, Deleted.count
    assert Page.exists?(@one.id)
  end

  test "undoing a new page keeps it" do
    change = RadiantDrafts::Change.create!(kind: "page", title: "Fresh", author: @dana, author_name: "Dana", base: {}, state: "waiting", sent_at: Time.current,
                                           wanted: snapshot(@two).merge("title" => "Fresh", "slug" => "fresh", "parent_id" => @home.id))
    change.approve(@dean, seen: change.merge.fingerprint)
    change.reload.undo(@dean, seen: change.undo_merge.fingerprint)
    assert_equal [["Fresh", "Dean"]], Deleted.all.map { [_1.title, _1.user_name] }
  end

  test "for administrators only, and the remove screen says it can come back" do
    get "/admin/pages/#{@one.id}/remove"
    assert_match(/for 3 months/, words)
    delete_page(@one)
    id = deleted(@one).id
    sign_in(@dana)
    get "/admin/changes"
    assert_select "#secondary_navigation", text: /Deleted pages/, count: 0
    get "/admin/changes/deleted"
    assert_redirected_to "/admin/pages"
    put "/admin/changes/deleted/#{id}/bring_back"
    delete "/admin/changes/deleted/#{id}"
    assert_equal [2, false], [Deleted.count, Page.exists?(@one.id)]
  end

  test "it's under Content when changes don't wait for approval" do
    Radiant::Config[RadiantDrafts::APPROVALS] = "false"
    get "/admin/changes/deleted"
    assert_response :success
    assert_select "#navigation .current", "Content"
    assert_select "#secondary_navigation a.current", "Deleted pages"
    sign_in(@dana)
    get "/admin/pages"
    assert_select "#secondary_navigation", text: /Deleted pages/, count: 0
  end
end
