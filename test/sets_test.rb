require "test_helper"

# Several changes sent and decided together, and a time to go live.
class SetsTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @dana, @tia = user("admin", admin: true), user("dana", designer: true), user("tia", approves_changes: true)
    @layout = Layout.create!(name: "Main", content: "<r:content />")
    @home = page("Home", body: "Welcome").tap { _1.update!(layout: @layout) }
    @walk, @picnic = page("Walk", parent: @home, body: "Sunday"), page("Picnic", parent: @home, body: "Food")
    @one, @two, @three = change(@walk, by: @dana, state: "later", title: "Tree walk"), change(@picnic, by: @dana, state: "later", title: "Big picnic"), change(@layout, by: @dana, state: "later", content: "WIDE <r:content />")
    ActionMailer::Base.deliveries.clear
    sign_in @dana
  end

  def gather(*changes, **extra)
    post "/admin/changes/sets", params: { ids: changes.map(&:id), name: "Winter", **extra }
    RadiantDrafts::ChangeSet.order(:id).last
  end

  def live = [@walk, @picnic].map { _1.reload.title } + [@layout.reload.content]
  def states = [@one, @two, @three].map { _1.reload.state }
  def decide(set, what = "approve", **extra)
    get "/admin/changes/sets/#{set.id}#{'/undo' if what == 'undo'}"
    assert_response :success
    put "/admin/changes/sets/#{set.id}/#{what}", params: { seen: seen }.merge(extra)
  end
  NEW = ["Tree walk", "Big picnic", "WIDE <r:content />"].freeze
  OLD = ["Walk", "Picnic", "<r:content />"].freeze

  test "put together, sent, approved and undone" do
    get "/admin/changes"
    assert_select "#later + .scroll input[name='ids[]']", 3
    set = gather(@one, @two, @three)
    assert_redirected_to "/admin/changes/sets/#{set.id}"
    follow_redirect!
    assert_select "section.one", 3
    get "/admin/changes"
    assert_select "tr#set_#{set.id}", /3 changes/
    assert_select "tr[id^=change_]", 0
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    assert_equal %w[waiting] * 3, states
    assert_equal [["admin@example.nz"], "Some changes are waiting: Winter"], ActionMailer::Base.deliveries.map { [_1.to, _1.subject] }.first
    assert_equal 1, ActionMailer::Base.deliveries.size, "one email, only to somebody who can approve them all"
    assert_match(%r{/admin/changes/sets/#{set.id}$}, ActionMailer::Base.deliveries.first.body.to_s)

    sign_in @tia
    get "/admin/changes/sets/#{set.id}"
    assert_response :not_found
    sign_in @admin
    get "/admin/changes"
    assert_match(/Changes \(1\)/, response.body)
    decide set
    assert_equal [%w[approved] * 3, NEW], [states, live]
    get "/admin/changes/sets/#{set.id}"
    assert_response :success
    decide set, "undo"
    assert_equal [%w[undone] * 3, OLD], [states, live]
  end

  test "none go live if one can't" do
    @two.update!(wanted: @two.wanted.merge("slug" => "walk"))
    set = gather(@one, @two, @three)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    sign_in @admin
    decide set
    assert_match(/can't be saved like this/, flash[:error])
    assert_equal [%w[waiting] * 3, OLD], [states, live]
  end

  test "undoing is all or none as well, unless one is undone by itself first" do
    set = gather(@one, @two)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    sign_in @admin
    decide set
    @picnic.reload.update!(title: "Bigger picnic")
    get "/admin/changes/sets/#{set.id}/undo"
    put "/admin/changes/sets/#{set.id}/undo", params: { seen: seen }
    assert_match(/Choose/, flash[:error])
    assert_equal ["Tree walk", "Bigger picnic"], live.first(2)
    decide set, "undo", choices: { @two.id => { "title" => "change" } }
    assert_equal OLD.first(2), live.first(2)
  end

  test "choices belong to their own change" do
    set = gather(@one, @two)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    [@walk, @picnic].each { _1.reload.update!(title: "#{_1.title} live") }
    sign_in @admin
    decide set, choices: { @one.id => { "title" => "change" } }
    assert_match(/Choose/, flash[:error])
    decide set, choices: { @one.id => { "title" => "change" }, @two.id => { "title" => "live" } }
    assert_equal ["Tree walk", "Picnic live"], live.first(2)
    assert_equal %w[approved declined later], states
  end

  test "approving needs what was shown, for every one" do
    set = gather(@one, @two)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    sign_in @admin
    get "/admin/changes/sets/#{set.id}"
    shown = seen
    @picnic.reload.parts.first.update!(content: "Moved")
    put "/admin/changes/sets/#{set.id}/approve", params: { seen: shown }
    assert_match(/altered since/, flash[:error])
    assert_equal OLD.first(2), live.first(2)
  end

  test "one in a set can't be sent or decided by itself, and is edited without being sent" do
    set = gather(@one, @two)
    put "/admin/changes/#{@one.id}/send_for_approval"
    assert_equal "later", @one.reload.state
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    put "/admin/changes/#{@one.id}/take_back"
    delete "/admin/changes/#{@one.id}"
    assert_equal "waiting", @one.reload.state
    fields = form("/admin/pages/#{@walk.id}/edit?change=#{@one.id}")
    assert_select "#drafts_buttons button", 1
    send_form @walk, fields.merge("page[title]" => "Trees"), drafts: "later"
    assert_equal ["waiting", "Trees"], @one.reload.then { [_1.state, _1.wanted["title"]] }
    sign_in @admin
    %w[approve decline].each { |what| put "/admin/changes/#{@one.id}/#{what}", params: { seen: @one.merge.fingerprint } }
    assert_match(/part of a set/, flash[:error])
    assert_equal %w[waiting waiting later], states
  end

  test "only its author's own unsent changes go in, one to each page" do
    theirs, sent = change(@home, by: @admin, state: "later", title: "X"), change(@home, by: @dana, title: "Y")
    post "/admin/changes/sets", params: { ids: [theirs.id, sent.id], name: "Mine" }
    assert_equal 0, RadiantDrafts::ChangeSet.count
    again = change(@walk, by: @dana, state: "later", body: "Again")
    post "/admin/changes/sets", params: { ids: [@one.id, again.id], name: "Twice" }
    assert_match(/only one change to each/, flash[:error])
    assert_equal [0, nil], [RadiantDrafts::ChangeSet.count, @one.reload.set_id]

    set = gather(@one, @two, theirs)
    assert_equal [@one, @two], set.changes_in.to_a
    gather(@three, into: set.id)
    assert_equal 3, set.reload.changes_in.size
    sign_in @admin
    post "/admin/changes/sets", params: { ids: [theirs.id], into: set.id }
    assert_response :not_found
    patch "/admin/changes/sets/#{set.id}", params: { name: "Theirs" }
    delete "/admin/changes/sets/#{set.id}"
    assert_equal "Winter", set.reload.name
  end

  test "an approver decides about somebody's set, but doesn't alter it" do
    set = gather(@one, @two)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    mine = change(@home, by: @admin, state: "later", title: "X")
    sign_in @admin
    post "/admin/changes/sets", params: { ids: [mine.id], into: set.id }
    patch "/admin/changes/sets/#{set.id}", params: { name: "Theirs" }
    delete "/admin/changes/sets/#{set.id}"
    assert_equal ["Winter", 2], [set.reload.name, set.changes_in.size]
  end

  test "somebody limited to their group's pages needs to be able to edit everything in a set" do
    group = RadiantReader::Group.create!(name: "North")
    lee = user("lee", approves_changes: true)
    RadiantReader::Reader.for_user(lee).groups << group
    @walk.reload.update!(owning_group: group)
    # The same number as the page, but not the same thing.
    layout = Layout.find_by(id: @walk.id) || Layout.create!(id: @walk.id, name: "Second", content: "x")
    second = change(layout, by: @dana, content: "y")
    set = gather(@one, @two)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    assert_equal [@one.id], RadiantDrafts::Change.visible_to(lee).ids
    sign_in lee
    put "/admin/changes/sets/#{set.id}/approve", params: { seen: "x" }
    assert_response :not_found
    get "/admin/changes/#{@one.id}"
    assert_response :success
    assert_select "#in_set a", 0
    get "/admin/changes/#{second.id}"
    assert_response :not_found
  end

  test "taking one out, splitting up and discarding" do
    set = gather(@one, @two)
    patch "/admin/changes/sets/#{set.id}", params: { name: "Spring", note: "Please" }
    assert_equal %w[Spring Please], [set.reload.name, set.note]
    delete "/admin/changes/sets/#{set.id}", params: { change: @one.id }
    assert_equal [nil, set.id], [@one.reload.set_id, @two.reload.set_id]
    delete "/admin/changes/#{@two.id}"
    assert_equal 0, RadiantDrafts::ChangeSet.count
    set = gather(@one, @three)
    delete "/admin/changes/sets/#{set.id}"
    assert_equal [nil, nil, 0], [@one.reload.set_id, @three.reload.set_id, RadiantDrafts::ChangeSet.count]
  end

  test "a page's preview has the rest of its set" do
    gather(@one, @three)
    @one.update!(wanted: @one.wanted.merge("part:body" => { "name" => "body", "filter_id" => nil, "content" => "New words" }))
    get "/admin/changes/#{@one.id}/preview"
    assert_equal "WIDE New words", response.body
    assert_equal OLD, live
  end

  # Times

  def at(time) = time.in_time_zone(RadiantDrafts.zone).strftime("%Y-%m-%dT%H:%M")

  test "approved for later, and put live by the first visit after" do
    Radiant::Config["local.timezone"] = "Auckland"
    [@one, @two].each { _1.update!(state: "waiting", sent_at: Time.current) }
    sign_in @admin
    get "/admin/changes/#{@one.id}"
    assert_select "input[type='datetime-local'][name=go_live_at][form=decide]"
    put "/admin/changes/#{@one.id}/approve", params: { seen: seen, go_live_at: "2030-07-01T09:00" }
    assert_equal ["scheduled", Time.utc(2030, 6, 30, 21)], @one.reload.then { [_1.state, _1.go_live_at] }
    email = ActionMailer::Base.deliveries.last
    assert_equal ["dana@example.nz"], email.to
    assert_match(/09:00 AM on July 01, 2030/, email.body.to_s)
    get "/admin/changes"
    assert_select "#scheduled + .scroll", /Walk.*09:00 AM on July 01, 2030/m
    get "/admin/pages/#{@walk.id}/edit"
    assert_select ".drafts-notice", /goes live at 09:00 AM on July 01, 2030/

    travel_to Time.utc(2030, 6, 30, 20, 59) do
      get "/walk"
      assert_equal "Walk", @walk.reload.title
    end
    travel_to Time.utc(2030, 6, 30, 21, 1) do
      reset!
      get "/picnic"
      assert_response :success
      assert_equal ["approved", "Tree walk"], [@one.reload.state, @walk.reload.title]
    end
    sign_in @admin
    get "/admin/changes/#{@one.id}/undo"
    put "/admin/changes/#{@one.id}/undo", params: { seen: seen }
    assert_equal "Walk", @walk.reload.title
  end

  test "it waits again if the live page was changed, or it can't be saved" do
    asking "everybody"
    changed, taken = @one, @two
    taken.update!(wanted: taken.wanted.merge("slug" => "taken"))
    [changed, taken].each { |made| made.update!(state: "waiting"); made.approve(@admin, seen: made.merge.fingerprint, go_live_at: 1.day.from_now) }
    @walk.reload.parts.first.update!(content: "Altered")
    page("Taken", parent: @home)
    ActionMailer::Base.deliveries.clear
    travel 2.days
    # By somebody who has to ask, whose visit it is makes no difference.
    sign_in @dana
    get "/admin/changes"
    assert_response :success
    assert_equal [%w[waiting waiting later], OLD], [states, live]
    assert_match(/changed after this was approved/, changed.reload.held)
    assert_match(/couldn't be saved/, taken.reload.held)
    assert_equal [2, 2], %w[admin@example.nz dana@example.nz].map { |to| ActionMailer::Base.deliveries.count { _1.to == [to] } }
    sign_in @admin
    get "/admin/changes/#{changed.id}"
    assert_select "#held", /didn't go live/
    approve changed
    assert_equal ["Tree walk", nil], [@walk.reload.title, changed.reload.held]
  end

  test "a set goes live together or waits together" do
    set = gather(@one, @two, @three)
    put "/admin/changes/sets/#{set.id}/send_for_approval"
    sign_in @admin
    decide set, go_live_at: at(1.day.from_now)
    assert_equal %w[scheduled] * 3, states
    @picnic.reload.update!(breadcrumb: "Altered")
    travel 2.days
    get "/"
    assert_equal [%w[waiting] * 3, OLD], [states, live]
    decide set, go_live_at: at(1.day.from_now)
    travel 2.days
    get "/"
    assert_equal [%w[approved] * 3, NEW], [states, live]
  end

  test "an approver can stop it, and an author can only ask for a time" do
    @one.update!(state: "waiting")
    put "/admin/changes/#{@one.id}/time", params: { go_live_at: at(1.day.from_now) }
    assert_equal "waiting", @one.reload.state
    travel 2.days
    get "/"
    assert_equal ["waiting", "Walk"], [@one.reload.state, @walk.reload.title], "asking for a time isn't approval"
    sign_in @admin
    put "/admin/changes/#{@one.id}/time", params: { go_live_at: "" }
    assert_response :forbidden
    get "/admin/changes/#{@one.id}"
    assert_select "input[name=go_live_at][value]"
    put "/admin/changes/#{@one.id}/approve", params: { seen: seen, go_live_at: "soon" }
    assert_match(/couldn't be understood/, flash[:error])
    put "/admin/changes/#{@one.id}/approve", params: { seen: @one.merge.fingerprint, go_live_at: at(1.day.from_now) }
    sign_in @dana
    put "/admin/changes/#{@one.id}/unschedule"
    assert_response :forbidden
    fields = form("/admin/pages/#{@walk.id}/edit")
    send_form @walk, fields.merge("page[title]" => "Sneaked in", "drafts_change" => @one.id), drafts: "send"
    assert_equal ["scheduled", "Tree walk"], @one.reload.then { [_1.state, _1.wanted["title"]] }
    sign_in @admin
    put "/admin/changes/#{@one.id}/unschedule"
    travel 2.days
    get "/"
    assert_equal ["waiting", "Walk"], [@one.reload.state, @walk.reload.title]
  end

  test "whoever approved is who last saved it, not whoever visits" do
    snippet = Snippet.create!(name: "menu", content: "Old")
    made = change(snippet, by: @dana, content: "New")
    made.approve(@admin, seen: made.merge.fingerprint, go_live_at: 1.day.from_now)
    travel 2.days
    # Somebody who has to ask can be the one whose visit it is.
    asking "everybody"
    sign_in @dana
    get "/admin/changes"
    assert_response :success
    assert_equal ["New", @admin.id], [snippet.reload.content, snippet.updated_by_id]
  end

  test "a visit is never stopped by it" do
    @one.update!(state: "waiting")
    @one.approve(@admin, seen: @one.merge.fingerprint, go_live_at: 1.day.from_now)
    travel 2.days
    RadiantDrafts::Snapshot.stub(:apply, ->(*) { raise "no" }) { get "/walk" }
    assert_response :success
    assert_equal ["waiting", "Walk"], [@one.reload.state, @walk.reload.title]
    RadiantDrafts::Change.stub(:due, -> { raise ActiveRecord::StatementInvalid }) { get "/walk" }
    assert_response :success
  end
end
