require "test_helper"

# What a change does to a page, without the screens.
class ChangeTest < ActiveSupport::TestCase
  setup do
    @admin, @tane = user("admin", admin: true), user("tane")
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "<p>First Sunday.</p>", sidebar: "Hats", fields: { Keywords: "trees" })
  end

  def approve(change, choices = {}) = RadiantDrafts::Change.find(change.id).approve(@admin, seen: RadiantDrafts::Change.find(change.id).merge.fingerprint, choices: choices)
  def undo(change, choices = {}) = RadiantDrafts::Change.find(change.id).undo(@admin, seen: RadiantDrafts::Change.find(change.id).undo_merge.fingerprint, choices: choices)

  test "a change leaves the page alone until it's approved, and only its own items change then" do
    was = snapshot(@walk)
    made = change(@walk, by: @tane, title: "Tree walk", body: "<p>Second Sunday.</p>")
    assert_equal was, snapshot(@walk)
    assert approve(made)
    assert_equal %w[title part:body], was.keys.reject { was[_1] == snapshot(@walk)[_1] }
    assert_equal ["Tree walk", "<p>Second Sunday.</p>"], [@walk.reload.title, body(@walk)]
    assert_equal ["approved", "Admin"], made.reload.then { [_1.state, _1.decided_by_name] }
  end

  test "parts and fields can be added and removed, and undoing puts them back" do
    was = snapshot(@walk)
    made = change(@walk, by: @tane, sidebar: nil, extra: "New")
    made.update!(wanted: made.wanted.except("field:Keywords").merge("field:Description" => { "name" => "Description", "content" => "A walk" }))
    approve(made)
    assert_equal %w[body extra], @walk.reload.parts.map(&:name).sort
    assert_equal %w[Description], @walk.fields.map(&:name)
    undo(made)
    assert_equal was.sort, snapshot(@walk).sort
    assert_equal ["undone", "Admin"], made.reload.then { [_1.state, _1.undone_by_name] }
  end

  test "edits to different parts of a page are both kept" do
    made = change(@walk, by: @tane, body: "<p>Second Sunday.</p>")
    @walk.parts.find_by(name: "sidebar").update!(content: "Hats and coats")
    @walk.update!(title: "Big walk")
    assert_empty made.reload.merge.clashes
    approve(made)
    assert_equal ["Big walk", "<p>Second Sunday.</p>", "Hats and coats"], [@walk.reload.title, body(@walk), body(@walk, "sidebar")]
  end

  test "somebody has to choose when both altered the same part" do
    made = change(@walk, by: @tane, title: "Tree walk", body: "<p>Second Sunday.</p>")
    @walk.parts.find_by(name: "body").update!(content: "<p>Third Sunday.</p>")
    assert_equal ["part:body"], made.reload.merge.clashes
    assert_raises(RadiantDrafts::Change::Refused) { approve(made) }
    assert_equal ["Walk", "<p>Third Sunday.</p>", "waiting"], [@walk.reload.title, body(@walk), made.reload.state]
    approve(made, "part:body" => "live")
    assert_equal ["Tree walk", "<p>Third Sunday.</p>"], [@walk.reload.title, body(@walk)]
    # Undoing takes back only what the change did.
    undo(made)
    assert_equal ["Walk", "<p>Third Sunday.</p>"], [@walk.reload.title, body(@walk)]
  end

  test "choosing the live page for everything turns the change down" do
    made = change(@walk, by: @tane, body: "<p>Second Sunday.</p>")
    @walk.parts.find_by(name: "body").update!(content: "<p>Third Sunday.</p>")
    assert_equal false, approve(made, "part:body" => "live")
    assert_equal ["declined", "The live page was kept as it was."], made.reload.then { [_1.state, _1.decision] }
    assert_equal "<p>Third Sunday.</p>", body(@walk)
  end

  test "undoing asks when the page has been edited since" do
    made = change(@walk, by: @tane, body: "<p>Second Sunday.</p>")
    approve(made)
    @walk.parts.find_by(name: "body").update!(content: "<p>Second Sunday, 10 am.</p>")
    assert_raises(RadiantDrafts::Change::Refused) { undo(made) }
    undo(made, "part:body" => "change")
    assert_equal "<p>First Sunday.</p>", body(@walk)
  end

  test "undoing isn't done twice, or when there's nothing left of the change" do
    made = change(@walk, by: @tane, body: "<p>Second Sunday.</p>")
    approve(made)
    @walk.parts.find_by(name: "body").update!(content: "<p>First Sunday.</p>")
    assert_equal I18n.t("radiant_drafts.refused.nothing_to_undo"), assert_raises(RadiantDrafts::Change::Refused) { undo(made) }.message
  end

  test "a decision is only on what was shown" do
    made = change(@walk, by: @tane, body: "<p>Second Sunday.</p>")
    seen = made.merge.fingerprint
    made.update!(wanted: made.wanted.merge("title" => "Something else"))
    assert_raises(RadiantDrafts::Change::Refused) { made.reload.approve(@admin, seen: seen) }
    seen = made.reload.merge.fingerprint
    @walk.update!(breadcrumb: "Walks")
    assert_raises(RadiantDrafts::Change::Refused) { made.reload.approve(@admin, seen: seen) }
    assert_raises(RadiantDrafts::Change::Refused) { made.reload.approve(@admin, seen: nil) }
    assert_equal "<p>First Sunday.</p>", body(@walk)
  end

  test "a page that can't be saved leaves everything as it was" do
    page("Taken", parent: @home)
    made = change(@walk, by: @tane, slug: "taken", body: "<p>Second Sunday.</p>")
    assert_raises(ActiveRecord::RecordInvalid) { approve(made) }
    assert_equal ["walk", "<p>First Sunday.</p>", "waiting", nil], [@walk.reload.slug, body(@walk), made.reload.state, made.before]
  end

  test "somebody with the page's form open is told that it has changed" do
    open_form = Page.find(@walk.id).lock_version
    approve(change(@walk, by: @tane, body: "<p>Second Sunday.</p>"))
    assert_operator @walk.reload.lock_version, :>, open_form
  end

  test "the last few decided changes are kept, and undecided ones always are" do
    Radiant::Config[RadiantDrafts::KEEP] = "2"
    waiting = change(@walk, by: @tane, title: "Waiting")
    made = 4.times.map { |i| change(@walk, by: @tane, sidebar: "Hats #{i}").tap { approve(_1) } }
    assert_equal [waiting, *made.last(2)].map(&:id), RadiantDrafts::Change.order(:id).ids
  end

  test "deleting a page deletes its changes" do
    change(@walk, by: @tane, title: "Tree walk")
    @walk.destroy
    assert_empty RadiantDrafts::Change.all
  end

  test "two parts of one name are kept apart" do
    @walk.parts.create!(name: "body", content: "Another")
    assert_equal ["<p>First Sunday.</p>", "Another"], snapshot(@walk).values_at("part:body", "part:body\t2").map { _1["content"] }
  end

  test "differences, by word, with long unchanged stretches left out" do
    of = ->(a, b) { RadiantDrafts::Differences.between(a, b) }
    assert_equal [[:same, "On the "], [:gone, "first"], [:added, "second"], [:same, " Sunday"]], of["On the first Sunday", "On the second Sunday"]
    assert_equal [[:added, "New"]], of["", "New"]
    assert_equal [[:gone, "Old"]], of[nil.to_s, ""].presence || of["Old", ""]
    long = (1..30).map { "Line #{_1}\n" }.join
    runs = of[long, long.sub("Line 15", "Row 15")]
    assert_equal [:skipped, :same, :gone, :added, :same, :skipped], runs.map(&:first)
    assert_equal [12, 13], [runs.first.last, runs.last.last]
    # Every text can be put back together from its differences.
    [["a b\nc", "a x b\nd\n"], ["<p>One</p>", "<p class=\"x\">One two</p>"], ["", "\n\n"], ["mānuka tree", "kānuka trees"]].each do |a, b|
      assert_equal [a, b], [%i[same gone], %i[same added]].map { |kinds| of[a, b].select { kinds.include?(_1.first) }.map(&:last).join }
    end
  end

  test "a long page is compared quickly" do
    old = Array.new(4000) { "<p>Line #{_1} with some words in it.</p>\n" }.join
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    RadiantDrafts::Differences.between(old, old.gsub("words", "other words"))
    RadiantDrafts::Differences.between(old.delete("\n"), old.delete("\n").sub("Line 9", "Row 9"))
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - began, :<, 5
  end

  test "what to look closely at" do
    look = ->(**items) { RadiantDrafts::CloserLook.new(change(@walk, by: @tane, **items).merge).findings }
    assert_empty look[title: "Tree walk", body: "<p>Second <b>Sunday</b>. <a href=\"/about/\">About</a></p>"]
    assert_equal [[:scripts]], look[body: "<p>First Sunday.</p><SCRIPT>alert(1)</SCRIPT>"]
    assert_equal [[:scripts]], look[body: "<img src=\"x.png\" onerror=\"alert(1)\">"]
    assert_equal [[:scripts]], look[body: "<a href=\"javascript:alert(1)\">x</a>"]
    assert_equal [[:forms]], look[body: "<form action=\"/x\">"]
    assert_equal [[:embedded]], look[body: "<iframe src=\"/x\">"]
    assert_equal [[:links, "example.org, evil.example.com"]], look[body: "<a href=\"https://example.org/a\">a</a><img src=\"//evil.example.com/x.png\">"]
    assert_equal [[:tags, "<r:title />"]], look[body: "<p>First Sunday. <r:title /></p>"]
    assert_equal [[:address], [:off_site]], look[slug: "walks", status_id: 1]
    assert_equal [[:removed, "sidebar"]], look[sidebar: nil]
    @walk.parts.find_by(name: "body").update!(content: "<script>one()</script><r:title />https://example.org")
    assert_equal [[:scripts]], look[body: "<script>two()</script><r:title />https://example.org"]
    assert_empty look[body: "<script>one()</script><r:title />https://example.org More"]
  end
end
