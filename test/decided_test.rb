require "test_helper"

# The Decided list, and how much is kept.
class DecidedTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @mere = user("admin", admin: true), user("mere")
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "Sunday")
    ActionMailer::Base.deliveries.clear
  end

  # Decided ones to pages that are there already, an hour apart.
  def decided(count, on: @walk, by: @mere)
    Array.new(count) { |n| change(on, by: by, state: "declined", title: "Try #{n}").tap { _1.update!(decided_at: (count - n).hours.ago) } }
  end

  def listed = css_select("#decided + .scroll tbody tr").map { _1["id"] }

  test "it's in pages, the latest first" do
    all = decided(45).map { "change_#{_1.id}" }.reverse
    sign_in @admin
    get "/admin/changes"
    assert_equal all.first(20), listed
    assert_equal [["Older", "/admin/changes?page=2#decided"]], css_select(".pagination a.next_page").map { [_1.text, _1["href"]] }
    get "/admin/changes?page=3"
    assert_equal all.last(5), listed
    assert_select ".pagination a.previous_page", "Newer"
    %w[99 0 -1 x].zip([5, 20, 20, 20]) { |page, size| get "/admin/changes?page=#{page}"; assert_equal size, listed.size, page }
    get "/admin/changes", params: { page: { a: 1 } }
    assert_response :success
  end

  test "no page links when there's one page" do
    decided(20)
    sign_in @admin
    get "/admin/changes"
    assert_equal 20, listed.size
    assert_select ".pagination", 0
  end

  test "a set is one row, whole, wherever it comes" do
    all = decided(21)
    set = RadiantDrafts::ChangeSet.create!(name: "Together", author: @mere, author_name: "Mere")
    all.values_at(0, 10, 20).each { _1.update!(set: set) }
    sign_in @admin
    get "/admin/changes"
    assert_equal ["set_#{set.id}", 19], [listed.first, listed.size]
    assert_select ".pagination", 0
  end

  test "people see only their own, in the pages and the count" do
    decided(25, by: @admin)
    mine = decided(2)
    sign_in @mere
    get "/admin/changes?page=2"
    assert_equal mine.map { "change_#{_1.id}" }.reverse, listed
  end

  test "one that's undone comes to the top" do
    old = change(@walk, by: @mere, title: "Trees")
    old.approve(@admin, seen: old.merge.fingerprint)
    old.update!(decided_at: 2.days.ago)
    decided(3, on: @home)
    sign_in @admin
    get "/admin/changes"
    assert_equal "change_#{old.id}", listed.last
    old.reload.undo(@admin, seen: old.undo_merge.fingerprint)
    get "/admin/changes"
    assert_equal "change_#{old.id}", listed.first
  end

  test "approving lets go of the copies it no longer needs" do
    made = change(@walk, by: @mere, title: "Trees")
    made.approve(@admin, seen: made.merge.fingerprint)
    assert_equal [{}, {}, "Walk", "Trees"], made.reload.then { [_1.base, _1.wanted, _1.before["title"], _1.after["title"]] }
    sign_in @admin
    get "/admin/changes/#{made.id}"
    assert_select "ins", "Trees"
    get "/admin/changes/#{made.id}/preview"
    assert_response :success
    assert_match(/Sunday/, response.body)
    made.undo(@admin, seen: made.undo_merge.fingerprint)
    assert_equal "Walk", @walk.reload.title
    get "/admin/changes/#{made.id}"
    assert_select "ins", "Trees"
  end

  test "only so many are kept to each thing, however they were decided" do
    Radiant::Config["drafts.keep_changes"] = "3"
    old, other = decided(5), decided(2, on: @home)
    waiting = change(@walk, by: @mere, state: "waiting", title: "Open")
    unsent = change(@walk, by: @mere, state: "later", title: "Open")
    new = change(@walk, by: @mere, title: "Last")
    new.decline(@admin, "No")
    assert_equal old.last(2) + other + [waiting, unsent, new], RadiantDrafts::Change.order(:id).to_a
  end

  test "new things that came to nothing are cleared too, by kind" do
    Radiant::Config["drafts.keep_changes"] = "2"
    make = ->(kind) { RadiantDrafts::Change.create!(kind: kind, title: "x", author: @mere, author_name: "Mere", base: {}, wanted: { "name" => "x#{RadiantDrafts::Change.count}" }, state: "waiting") }
    layout = make["layout"].tap { _1.decline(@admin, nil) }
    all = Array.new(4) { make["snippet"].tap { |made| made.decline(@admin, nil) } }
    assert_equal [layout] + all.last(2), RadiantDrafts::Change.order(:id).to_a
    # Approved, then undone.
    made = make["snippet"]
    made.approve(@admin, seen: made.merge.fingerprint)
    assert_equal 4, RadiantDrafts::Change.count
    made.undo(@admin, seen: made.undo_merge.fingerprint)
    assert_equal [layout, all.last, made], RadiantDrafts::Change.order(:id).to_a
  end

  test "a set that's just been decided is all kept to be shown" do
    Radiant::Config["drafts.keep_changes"] = "1"
    set = RadiantDrafts::ChangeSet.create!(name: "New", author: @mere, author_name: "Mere")
    all = %w[one two three].map { |name| RadiantDrafts::Change.create!(kind: "snippet", title: name, author: @mere, author_name: "Mere", base: {}, wanted: { "name" => name }, state: "waiting", set: set) }
    RadiantDrafts::Decision.new(all).decline(@admin, nil)
    assert_equal 3, set.reload.changes_in.size
    again = RadiantDrafts::Change.create!(kind: "snippet", title: "z", author: @mere, author_name: "Mere", base: {}, wanted: { "name" => "z" }, state: "waiting")
    again.decline(@admin, nil)
    assert_equal [[again], 0], [RadiantDrafts::Change.all.to_a, RadiantDrafts::ChangeSet.count]
  end
end
