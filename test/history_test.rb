require "test_helper"

# A page's history: a version at each save, whatever does the saving.
class HistoryTest < ActiveSupport::TestCase
  include RadiantDrafts

  setup do
    @jane = user("jane")
    @home = page("Home", body: "Welcome")
    @page = page("Timber", parent: @home, body: "Old words", sidebar: "Side")
    UserActionObserver.current_user = @jane
  end

  teardown { UserActionObserver.current_user = nil }

  def versions(page = @page) = SavedVersion.where(subject_id: page.id).order(:id)
  def hows(page = @page) = versions(page).map(&:how)
  def write(content, name = "body", page: @page) = Page.find(page.id).update!(parts_attributes: [{ id: PagePart.find_by(page_id: page.id, name: name).id, content: content }])
  def forget_all = SavedVersion.delete_all

  test "a new page has one version, with everything on it" do
    assert_equal ["saved"], hows
    version = versions.first
    assert version.made_new?
    assert_equal "Old words", version.contents["part:body"]["content"]
    assert_equal snapshot(@page), version.contents
  end

  test "a save makes one version, however much of the page it changes" do
    Page.find(@page.id).update!(title: "Wood", parts_attributes: @page.parts.map { { id: _1.id, content: "New #{_1.name}" } })
    assert_equal 2, versions.count
    version = versions.last
    assert_equal %w[part:body part:sidebar title], version.altered.sort
    assert_equal ["Jane", @jane.id, "saved"], [version.user_name, version.user_id, version.how]
    assert_equal snapshot(@page), version.contents
  end

  test "a save that changes nothing isn't kept" do
    record = Page.find(@page.id)
    record.touch
    record.save!
    record.update!(updated_at: 1.hour.from_now)
    assert_equal 1, versions.count
  end

  test "the time that Radiant's form leaves off a page's date isn't a change, but a new date is" do
    day = Time.zone.local(2026, 5, 4)
    Page.find(@page.id).update!(published_at: day + 14.hours)
    count = versions.count
    Page.find(@page.id).update!(published_at: day)
    assert_equal count, versions.count
    Page.find(@page.id).update!(published_at: day - 1.day)
    assert_equal ["published_at"], versions.last.altered
    Page.find(@page.id).update!(published_at: day - 10.hours)
    assert_equal count + 2, versions.count
  end

  test "moving a page isn't part of its history" do
    other = page("Other", parent: @home)
    Page.find(@page.id).update!(parent_id: other.id)
    assert_equal 1, versions.count
  end

  test "a page from before begins with how it was" do
    forget_all
    Page.where(id: @page.id).update_all(updated_at: Time.utc(2025, 2, 2))
    write("New words")
    assert_equal %w[began saved], hows
    assert_equal "Old words", versions.first.contents["part:body"]["content"]
    assert_equal Time.utc(2025, 2, 2), versions.first.created_at
    assert_nil versions.first.user_name
    assert_equal ["part:body"], versions.last.altered
  end

  test "a part, field or file saved, added or taken off by itself" do
    forget_all
    PagePart.find_by(page_id: @page.id, name: "body").update!(content: "By itself")
    assert_equal %w[began saved], hows
    PagePart.create!(page_id: @page.id, name: "extra", content: "x")
    assert_equal ["part:extra"], versions.last.altered
    PagePart.find_by(page_id: @page.id, name: "extra").destroy!
    assert_equal ["part:extra"], versions.last.altered
    PageField.create!(name: "Keywords", content: "wood").update!(page_id: @page.id)
    assert_equal ["field:Keywords"], versions.last.altered
    file = asset("Plan")
    RadiantClipped::PageAttachment.create!(page_id: @page.id, asset_id: file.id)
    assert_equal ["files"], versions.last.altered
    RadiantClipped::Asset.find(file.id).destroy!
    assert_equal [["files"], []], [versions.last.altered, versions.last.contents["files"]]
    assert_equal 7, versions.count
  end

  test "a part moved to another page is in both pages' histories" do
    other = page("Other", parent: @home)
    PagePart.find_by(page_id: @page.id, name: "sidebar").update!(page_id: other.id)
    assert_equal ["part:sidebar"], versions.last.altered
    assert_equal ["part:sidebar"], versions(other).last.altered
  end

  test "a save that fails or is taken back leaves nothing, and the next is right" do
    forget_all
    Page.transaction do
      write("Taken back")
      raise ActiveRecord::Rollback
    end
    assert_empty versions
    assert_raises(ActiveRecord::RecordInvalid) { Page.find(@page.id).update!(title: "", slug: "x") }
    assert_empty versions
    write("Kept")
    assert_equal %w[began saved], hows
    assert_equal "Old words", versions.first.contents["part:body"]["content"]
  end

  test "part of a save taken back inside a bigger one" do
    forget_all
    Page.transaction do
      Page.transaction(requires_new: true) do
        write("Taken back")
        raise ActiveRecord::Rollback
      end
      write("Kept")
    end
    assert_equal %w[began saved], hows
    assert_equal "Old words", versions.first.contents["part:body"]["content"]
    assert_equal "Kept", versions.last.contents["part:body"]["content"]
  end

  test "several saves in one go are one version" do
    Page.transaction do
      write("One")
      write("Two")
      write("Side two", "sidebar")
    end
    assert_equal 2, versions.count
    assert_equal "Two", versions.last.contents["part:body"]["content"]
  end

  test "what's written straight to the database is caught up with" do
    PagePart.where(page_id: @page.id, name: "body").update_all(content: "Straight in")
    write("After")
    assert_equal %w[saved elsewhere saved], hows
    assert_equal "Straight in", versions.second.contents["part:body"]["content"]
    assert_nil versions.second.user_name
  end

  test "something new that's empty isn't a difference" do
    version = versions.first
    contents = version.contents.except("files")
    contents["part:body"] = contents["part:body"].merge("something_new" => nil)
    version.update!(contents: contents)
    write("After")
    assert_equal %w[saved saved], hows
    assert_equal ["part:body"], versions.last.what_it_did.changed
  end

  test "an approved change says who wrote it and who approved it, and undoing says who undid it" do
    tom = user("tom")
    dean = user("dean", admin: true)
    change = change(@page, by: tom, body: "Tom's words")
    change.approve(dean, seen: change.merge.fingerprint)
    version = versions.last
    assert_equal ["approved", "Tom", "Dean", change.id], [version.how, version.user_name, version.approved_by_name, version.change_id]
    change.reload.undo(dean, seen: change.undo_merge.fingerprint)
    version = versions.last
    assert_equal ["undone", "Dean", nil, change.id], [version.how, version.user_name, version.approved_by_name, version.change_id]
    write("Ordinary")
    assert_equal ["saved", "Jane", nil, nil], [versions.last.how, versions.last.user_name, versions.last.approved_by_name, versions.last.change_id]
  end

  test "a preview leaves nothing" do
    forget_all
    change = change(@page, by: @jane, body: "Not yet")
    Preview.new(change, ActionDispatch::TestRequest.create, ActionDispatch::TestResponse.new).draw
    assert_empty versions
  end

  test "all are kept for three months, and after that the last ten" do
    12.times { write("Words #{_1}") }
    assert_equal 13, versions.count
    SavedVersion.update_all(created_at: 4.months.ago)
    write("Today")
    assert_equal 10, versions.count
    assert_equal "Today", versions.last.contents["part:body"]["content"]
  end

  test "last year's version isn't lost to a busy afternoon" do
    forget_all
    Page.where(id: @page.id).update_all(updated_at: 1.year.ago)
    15.times { write("Words #{_1}") }
    assert_equal 16, versions.count
    assert versions.first.began?
  end

  test "a page deleted for good takes its history, and that of the pages below it" do
    below = page("Below", parent: @page, body: "x")
    write("Again")
    Page.find(@page.id).destroy!
    assert_equal 2, versions.count
    RadiantDrafts::DeletedPage.find_by(page_id: @page.id).delete_for_good
    assert_empty versions
    assert_empty versions(below)
    assert_equal 1, versions(@home).count
  end

  test "a fault in keeping a version doesn't look like a failed save, and the next catches up" do
    History.stub(:forget_old, ->(*) { raise "broken" }) { write("New words") }
    assert_equal "New words", body(@page)
    assert_equal 1, versions.count
    write("Newer words")
    assert_equal %w[saved elsewhere saved], hows
  end

  test "long pages take little room" do
    write("Rimu and kauri. " * 3_000)
    size = SavedVersion.connection.select_value("SELECT LENGTH(contents) FROM radiant_drafts_versions ORDER BY id DESC LIMIT 1")
    assert_operator size.to_i, :<, 2_000
    assert_equal 48_000, versions.last.contents["part:body"]["content"].size
  end

  test "words in other alphabets come back as they were" do
    write("Māori kauri – 木 🌲")
    assert_equal "Māori kauri – 木 🌲", versions.last.reload.contents["part:body"]["content"]
  end
end
