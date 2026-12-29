require "test_helper"

# Changes that an AI assistant suggests.
class LoudFilter < TextFilter
  filter_name "Loud"
end

class AssistantTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @dean = user("admin", admin: true), user("dean", designer: true)
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "We meet on Sunday.\r\nBring a <r:title /> hat.", fields: { Description: "A walk" }, mailer: "to: secret@example.nz")
    RadiantAssistant::Settings.save(RadiantAssistant::ON => "1", RadiantAssistant::SUGGEST => "1", RadiantAssistant::READ_PRIVATE_PAGES => "0")
    @link = connect(@dean)
    ActionMailer::Base.deliveries.clear
  end

  def connect(user, name: "Claude", can_suggest: true) = RadiantAssistant::Connection.start(user: user, name: name, can_suggest: can_suggest)

  def ask(name, link: @link, **input)
    ability = RadiantAssistant.abilities_for(link).find { _1.name == name.to_s } or raise "no ability #{name}"
    answer = ability.call(input, RadiantAssistant::Context.new(link))
    answer.is_a?(String) ? answer : JSON.parse(answer.to_json)
  end

  def version(page = @walk) = RadiantAssistant::PageText.version(Page.find(page.id))
  def suggest(page = @walk, link: @link, **input) = ask(:suggest_change, link: link, page: page.path, version: version(page), reason: "Asked to", **input)
  def suggest_page(link: @link, **input) = ask(:suggest_page, link: link, **{ below: "/", title: "Seed swap", reason: "Asked to", parts: [{ name: "body", text: "Bring seeds" }] }.merge(input))
  def refusal = assert_raises(RadiantAssistant::Refusal) { yield }.message
  def last = RadiantDrafts::Change.order(:id).last

  # As an AI program connects.
  def call_tool(link, method, **params)
    post "/admin/assistant/mcp", params: { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json,
      headers: { "Authorization" => "Bearer #{link.token}", "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }
    response.parsed_body
  end

  test "over the connection itself" do
    names = call_tool(@link, "tools/list").dig("result", "tools").map { _1["name"] }
    mine = %w[suggest_change suggest_page my_suggestions withdraw_suggestion]
    assert_empty mine - names
    assert_empty names.grep(/approve|publish|undo|delete|decide/)
    plain = connect(@dean, can_suggest: false)
    assert_empty call_tool(plain, "tools/list").dig("result", "tools").map { _1["name"] } & mine
    refused = call_tool(plain, "tools/call", name: "suggest_page", arguments: { below: "/", title: "x", reason: "x", parts: [] })
    assert refused["error"] || refused.dig("result", "isError")

    read = JSON.parse(call_tool(@link, "tools/call", name: "read_page", arguments: { page: "/walk" }).dig("result", "content", 0, "text"))
    answer = call_tool(@link, "tools/call", name: "suggest_change", arguments: { page: "/walk", version: read["version"], reason: "New day",
      edits: [{ part: "body", find: "Sunday", with: "Saturday" }], fields: [{ name: "Description", text: "A Saturday walk" }] })
    refute answer.dig("result", "isError"), answer.inspect
    assert_equal [%w[part:body field:Description], "waiting", "Dean's assistant (Claude)", @dean, "New day"],
                 [last.merge.changed, last.state, last.author_name, last.author, last.note]
    assert_equal "We meet on Saturday.\nBring a <r:title /> hat.", last.wanted["part:body"]["content"]
    assert_equal ["suggest_change", "/walk"], RadiantAssistant::Use.last.values_at(:ability, :subject)
    assert_match(/Sunday/, body(@walk))
  end

  test "an administrator's assistant has to wait for a person too" do
    suggest(link: connect(@admin), title: "Tree walk")
    assert_equal ["waiting", "Walk"], [last.state, @walk.reload.title]
    sign_in @admin
    get "/admin/changes/#{last.id}"
    assert_select ".by_assistant"
    assert_match "frame-src 'self'", response.headers["Content-Security-Policy"]
    approve last
    assert_equal "Tree walk", @walk.reload.title
  end

  test "parts are replaced, added and filtered, and what's left out stays" do
    suggest(title: "Tree walk", breadcrumb: "Trees", slug: "trees", parts: [{ name: "Body", text: "All new" }, { name: "side", text: "*Hi*", filter: "loud" }], fields: [{ name: "Keywords", text: "trees" }])
    wanted = last.wanted
    assert_equal ["Tree walk", "Trees", "trees", "All new", "A walk", "trees"], [*wanted.values_at("title", "breadcrumb", "slug"), wanted["part:body"]["content"], wanted["field:Description"]["content"], wanted["field:Keywords"]["content"]]
    assert_equal "Loud", wanted["part:side"]["filter_id"]
    assert_equal "to: secret@example.nz", wanted["part:mailer"]["content"]
  end

  test "mistakes go back with the reason, and nothing's kept" do
    { /changed since you read it/ => -> { ask(:suggest_change, page: "/walk", version: "old", reason: "x", title: "x") },
      /no <r:nonsense> tag|There's no <r:nonsense>/ => -> { suggest(parts: [{ name: "body", text: "<r:nonsense />" }]) },
      /never closed/ => -> { suggest(edits: [{ part: "body", find: "Sunday", with: "<r:children:each>" }]) },
      /2 times/ => -> { suggest(edits: [{ part: "body", find: "ea", with: "x" }]) && raise },
      /0 times/ => -> { suggest(edits: [{ part: "body", find: "Monday", with: "x" }]) },
      /no part called side/ => -> { suggest(edits: [{ part: "side", find: "x", with: "y" }]) },
      /no text filter called Word/ => -> { suggest(parts: [{ name: "body", text: "x", filter: "Word" }]) },
      /only once/ => -> { suggest(parts: [{ name: "body", text: "x" }, { name: "Body", text: "y" }]) },
      /needs a name/ => -> { suggest(parts: [{ name: " ", text: "x" }]) },
      /same as the page is now/ => -> { suggest(title: "Walk") },
      /can't be saved/ => -> { suggest(slug: "not an address") },
      /what the change does/ => -> { ask(:suggest_change, page: "/walk", version: version, reason: " ", title: "x") },
      /isn't at \/nowhere/ => -> { ask(:suggest_change, page: "/nowhere", version: "x", reason: "x", title: "x") } }.each do |why, try|
      @walk.parts.find_by(name: "body").update!(content: "We meet on Sunday. ea ea") if why == /2 times/
      assert_match why, refusal(&try)
    end
    assert_equal 0, RadiantDrafts::Change.count
  end

  test "a mistake that was in the page already doesn't stop a change" do
    @walk.parts.find_by(name: "body").update!(content: "<r:old_one /> Sunday")
    suggest(edits: [{ part: "body", find: "Sunday", with: "Monday" }])
    assert_equal "<r:old_one /> Monday", last.wanted["part:body"]["content"]
    @link = connect(@dean)
    assert_match(/old_one/, refusal { suggest(edits: [{ part: "body", find: "Sunday", with: "<r:old_one />" }]) })
  end

  test "a long part can't be replaced by one that's only seen some of it" do
    @walk.parts.find_by(name: "body").update!(content: "#{'long ' * 5000}end")
    assert_match(/Use edits/, refusal { suggest(parts: [{ name: "body", text: "short" }]) })
    suggest(edits: [{ part: "body", find: "end", with: "finish" }])
    assert_equal 25_006, last.wanted["part:body"]["content"].size
  end

  test "it can't touch what assistants aren't shown" do
    assert_match(/aren't shown mailer/, refusal { suggest(parts: [{ name: "mailer", text: "to: me@example.com" }]) })
    message = refusal { suggest(edits: [{ part: " Mailer ", find: "secret", with: "x" }]) }
    assert_match(/no part|aren't shown/, message)
    assert_no_match(/secret@/, message)
    assert_match(/aren't shown config/, refusal { suggest_page(parts: [{ name: "config", text: "x" }]) })
    draft = page("Plans", parent: @home, status: 1, published_at: nil, body: "x")
    assert_match(/may not see it/, refusal { suggest(draft, title: "x") })
    assert_match(/may not see it/, refusal { suggest_page(below: draft.id.to_s) })
    RadiantAssistant::Settings.save(RadiantAssistant::READ_PRIVATE_PAGES => "1")
    suggest(draft, title: "Our plans")
    assert_equal "Our plans", last.wanted["title"]
  end

  test "it can't say who may edit a page" do
    limits = Module.new { def self.access_field?(name) = name == "secretary_reader_id" }
    stub_const(Object, :RadiantMembershipManager, Module.new.tap { |mm| mm.const_set(:Admin, Module.new.tap { |a| a.const_set(:AccessFieldLimits, limits) }) }, exists: false) do
      link = connect(@admin)
      assert_match(/only a person/, refusal { suggest(link: link, fields: [{ name: "secretary_reader_id", text: "1" }]) })
      assert_match(/only a person/, refusal { suggest_page(link: link, fields: [{ name: "secretary_reader_id", text: "1" }]) })
    end
  end

  test "a limited person's assistant has the same limits" do
    group = RadiantReader::Group.create!(name: "North")
    lee = user("lee")
    RadiantReader::Reader.for_user(lee).groups << group
    link = connect(lee)
    assert_match(/can't edit that page/, refusal { suggest(link: link, title: "x") })
    assert_match(/can't edit that page/, refusal { suggest_page(link: link) })
    @walk.reload.update!(owning_group: group)
    suggest(link: link, edits: [{ part: "body", find: "Sunday", with: "Monday" }])
    link = connect(lee, name: "Other")
    assert_match(/can't be saved/, refusal { suggest(link: link, edits: [{ part: "body", find: "Sunday", with: "<r:title />" }]) })
    assert_match(/can't be saved/, refusal { suggest_page(link: link, below: "/walk", parts: [{ name: "body", text: "<r:title />" }]) })
    suggest_page(link: link, below: "/walk")

    # Somebody limited who can approve sees a new page under theirs, and no other.
    suggest_page(below: "/", title: "Elsewhere")
    lee.update!(approves_changes: true)
    seen = RadiantDrafts::Change.visible_to(lee)
    assert_equal ["Walk", "Seed swap"], seen.order(:id).map(&:title)
    assert seen.all? { RadiantDrafts.can_decide?(lee, _1) }
    assert_not RadiantDrafts.can_decide?(lee, last)
  end

  test "a new page isn't made until it's approved" do
    count = Page.count
    answer = suggest_page(title: "Seed Swap & Tea", parts: [{ name: "body", text: "Bring <r:title /> seeds" }], fields: [{ name: "Description", text: "Swap" }])
    assert_equal [count, "waiting", nil, "Seed Swap & Tea"], [Page.count, last.state, last.subject_id, last.title]
    assert_equal "/admin/changes/#{last.id}", answer["where_they_decide"]
    assert_equal ["part:body"], last.wanted.keys.grep(/\Apart:/), "no empty parts it didn't ask for"
    assert_match(/address seed-swap-tea/, refusal { page("There", parent: @home, slug: "seed-swap-tea") && suggest_page(title: "Seed swap tea") })
    Page.find_by(title: "There").destroy

    sign_in @admin
    get "/admin/changes"
    assert_select "#change_#{last.id}", /Seed Swap & Tea.*New page.*Dean's assistant/m
    get "/admin/changes/#{last.id}"
    assert_select ".item", /Under.*Home/m
    assert_select ".look li", /goes on the site/
    assert_select ".look li", { text: /address changes|page type/, count: 0 }
    get "/admin/changes/#{last.id}/preview"
    assert_match(/Bring Seed Swap &(amp;)? Tea seeds/, response.body)
    assert_match "default-src 'self'", response.headers["Content-Security-Policy"]
    assert_equal count, Page.count

    # A person can edit it first.
    fields = form("/admin/pages/#{@home.id}/children/new?change=#{last.id}")
    assert_equal "Bring <r:title /> seeds", fields.values.find { _1.to_s.include?("seeds") }
    assert_select "#editing_change", /a change by Dean's assistant/
    assert_select "#drafts_buttons", /isn't made until/
    post "/admin/pages", params: fields.merge("page[title]" => "Seed swap", "drafts" => "keep")
    assert_redirected_to "/admin/changes/#{last.id}"
    assert_equal [count, "Seed swap", "Admin", "waiting", @home.id], [Page.count, last.wanted["title"], last.edited_by_name, last.state, last.wanted["parent_id"]]
    assert_match(/person has worked on this/, refusal { ask(:withdraw_suggestion, suggestion: last.id) })

    approve last
    made = Page.find(last.subject_id)
    assert_equal [@home, "Seed swap", 100, "/seed-swap-tea/"], [made.parent, made.title, made.status_id, made.path]
    get "/seed-swap-tea"
    assert_match "Bring Seed swap seeds", response.body

    below = page("Below", parent: made)
    get "/admin/changes/#{last.id}/undo"
    put "/admin/changes/#{last.id}/undo", params: { seen: seen }
    assert Page.exists?(made.id), "it has a page below it"
    below.destroy
    put "/admin/changes/#{last.id}/undo", params: { seen: last.undo_merge.fingerprint }
    assert_equal [false, "undone"], [Page.exists?(made.id), last.state]
    get "/admin/changes/#{last.id}"
    assert_response :success
  end

  test "a new page whose place has gone can't be approved" do
    suggest_page(below: "/walk")
    @walk.reload.destroy
    sign_in @admin
    approve last
    assert_match(/has been deleted/, flash[:error])
    assert_equal ["waiting", 0], [last.state, Page.where(title: "Seed swap").count]
    get "/admin/changes/#{last.id}/preview"
    assert_response :success
  end

  test "ten can wait at once, or as many as the site says" do
    Radiant::Config["drafts.assistant_most_waiting"] = "2"
    suggest(title: "One")
    assert_match(/already suggested a change to that page.*#{last.id}/, refusal { suggest(title: "Two") })
    suggest_page
    assert_match(/already have 2/, refusal { suggest_page(title: "Three") })
    suggest(title: "Another's", link: connect(@admin))
    ask(:withdraw_suggestion, suggestion: RadiantDrafts::Change.first.id)
    suggest_page(title: "Three")
    Radiant::Config["drafts.assistant_most_waiting"] = nil
    assert_equal 10, RadiantDrafts.most_waiting
  end

  test "it sees how its own are going, and withdraws only those" do
    assert_match(/haven't suggested/, ask(:my_suggestions))
    suggest(title: "One")
    first = last
    first.decline(@admin, "Not this year")
    suggest(title: "Two")
    second = last
    suggest(@home, title: "Theirs", link: connect(@dean, name: "Other"))
    theirs = last
    assert_equal [[second.id, "Waiting for approval", nil], [first.id, "Turned down", "Not this year"]],
                 ask(:my_suggestions)["suggestions"].map { _1.values_at("suggestion", "state", "their_reason") }
    [theirs.id, change(@home, by: @dean, title: "x").id, 999].each { |id| assert_match(/haven't made/, refusal { ask(:withdraw_suggestion, suggestion: id) }) }
    assert_match(/already decided/, refusal { ask(:withdraw_suggestion, suggestion: first.id) })
    ask(:withdraw_suggestion, suggestion: second.id)
    assert_equal ["withdrawn", "Walk"], [second.reload.state, @walk.reload.title]
    sign_in @admin
    get "/admin/changes/#{second.id}"
    assert_select "#state", /Withdrawn.*Dean's assistant/m
    assert_select "iframe", 0
    assert_select "#change_#{second.id}", 0
  end

  test "withdrawing can't push out what a person could undo" do
    Radiant::Config["drafts.keep_changes"] = "2"
    sign_in @admin
    suggest(title: "Kept")
    approve(kept = last)
    4.times do |n|
      suggest(title: "Again #{n}")
      ask(:withdraw_suggestion, suggestion: last.id)
    end
    assert RadiantDrafts::Change.exists?(kept.id)
    assert_equal 2, RadiantDrafts::Change.where(state: "withdrawn").count
    3.times { suggest_page.then { ask(:withdraw_suggestion, suggestion: _1["suggestion"]) } }
    assert_equal 2, RadiantDrafts::Change.where(state: "withdrawn", subject_id: nil).count
  end

  test "its owner can take it back, and it's theirs from then on" do
    suggest(title: "One")
    sign_in @dean
    get "/admin/pages/#{@walk.id}/edit"
    assert_select ".drafts-notice", /Dean's assistant \(Claude\) has a change/
    put "/admin/changes/#{last.id}/take_back"
    assert_equal "later", last.state
    assert_match(/already decided/, refusal { ask(:withdraw_suggestion, suggestion: last.id) })
    put "/admin/changes/#{last.id}/send_for_approval"
    assert_equal [["admin@example.nz"]], ActionMailer::Base.deliveries.map(&:to), "a person sent it, so it's emailed now"
    travel 3.hours
    get "/"
    assert_equal 1, ActionMailer::Base.deliveries.size
  end

  test "one email a day, to those who can decide" do
    Radiant::Config["site.host"] = "example.org"
    tia = user("tia", approves_changes: true, designer: true)
    user("lee", approves_changes: true) # limited to a group's pages, and these aren't
    suggest(title: "One")
    suggest_page(title: "<b>Bold</b>\nBcc: x@example.com")
    get "/"
    assert_empty ActionMailer::Base.deliveries, "an hour is left for the rest"
    travel 61.minutes
    get "/walk"
    assert_response :success
    assert_equal [%w[admin@example.nz], %w[tia@example.nz]], ActionMailer::Base.deliveries.map(&:to).sort
    email = ActionMailer::Base.deliveries.first
    assert_equal "Assistants have suggested 2 changes", email.subject
    assert_match(%r{\* Walk \(Dean's assistant \(Claude\)\)\n\s+http://example.org/admin/changes/#{RadiantDrafts::Change.first.id}}, email.body.to_s)
    assert_match "* <b>Bold</b> Bcc: x@example.com (", email.body.to_s
    suggest(@home, title: "Later")
    travel 2.hours
    get "/"
    assert_equal 2, ActionMailer::Base.deliveries.size
    travel 23.hours
    2.times { get "/" }
    assert_equal ["An assistant has suggested a change"] * 2, ActionMailer::Base.deliveries.drop(2).map(&:subject)

    ActionMailer::Base.deliveries.clear
    sign_in tia
    put "/admin/changes/#{RadiantDrafts::Change.first.id}/decline", params: { decision: "No" }
    assert_equal [["dean@example.nz"], "Your assistant's change to Walk was turned down"], ActionMailer::Base.deliveries.sole.then { [_1.to, _1.subject] }
  end

  test "whose assistant it is hears too, if they can approve, and none are sent with emails off" do
    suggest(link: connect(@admin), title: "One")
    Radiant::Config["drafts.send_emails"] = "false"
    travel 2.hours
    get "/"
    assert_empty ActionMailer::Base.deliveries
    Radiant::Config["drafts.send_emails"] = "true"
    get "/"
    assert_equal [["admin@example.nz"]], ActionMailer::Base.deliveries.map(&:to)
  end

  test "what's worth a closer look is pointed out" do
    suggest(edits: [{ part: "body", find: "Sunday", with: "Sun\u200Bday <script src=\"https://evil.example/x.js\"></script><img src=\"https://evil.example/?q=1\">" }])
    sign_in @admin
    get "/admin/changes/#{last.id}"
    assert_select ".look li", /don't show/
    assert_select ".look li", /script is added/
    assert_select ".look li", /evil\.example/
    get "/admin/changes/#{last.id}/preview"
    policy = response.headers["Content-Security-Policy"]
    ["script-src 'none'", "form-action 'none'", "default-src 'self' data:"].each { assert_includes policy, _1 }
    # A person's own can have pictures from elsewhere.
    get "/admin/changes/#{change(@home, by: @dean, title: 'x').id}/preview"
    assert_no_match(/default-src/, response.headers["Content-Security-Policy"])
  end

  test "turning suggestions off stops them, and leaves what's waiting" do
    suggest(title: "One")
    RadiantAssistant::Settings.save(RadiantAssistant::SUGGEST => "0")
    assert_raises(RuntimeError) { suggest(@home, title: "Two") }
    @link.destroy
    sign_in @admin
    approve last
    assert_equal "One", @walk.reload.title
  end

  test "the settings" do
    sign_in @admin
    get "/admin/changes/settings"
    assert_select "#assistants input[name=most_waiting][value='10']"
    patch "/admin/changes/settings", params: { who_asks: "nobody", keep: "10", most_waiting: "4" }
    assert_equal 4, RadiantDrafts.most_waiting
    patch "/admin/changes/settings", params: { who_asks: "nobody", keep: "10", most_waiting: "0" }
    assert_response :unprocessable_entity
    assert_equal 4, RadiantDrafts.most_waiting
  end
end
