require "test_helper"

# Who can approve, the settings, and the emails.
class ApproversTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @dana, @tia = user("admin", admin: true), user("dana", designer: true), user("tia", designer: true, approves_changes: true)
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "First Sunday.")
    ActionMailer::Base.deliveries.clear
  end

  def emails = ActionMailer::Base.deliveries.map { [_1.to, _1.subject] }.tap { ActionMailer::Base.deliveries.clear }

  test "only an administrator gives the tick" do
    sign_in @admin
    get "/admin/users/#{@dana.id}/edit"
    assert_select "#user_approves_changes:not([checked])"
    patch "/admin/users/#{@dana.id}", params: { user: { name: "Dana D", approves_changes: "1" } }
    assert_equal [true, "Dana D"], @dana.reload.then { [_1.approves_changes, _1.name] }
    patch "/admin/users/#{@dana.id}", params: { user: { name: "Dana" } }
    assert @dana.reload.approves_changes, "kept when it isn't sent"
    patch "/admin/users/#{@dana.id}", params: { user: { approves_changes: "0" } }
    post "/admin/users", params: { user: { name: "New", login: "newone", email: "n@example.nz", password: PASSWORD, password_confirmation: PASSWORD, approves_changes: "1" } }
    assert User.find_by(login: "newone").approves_changes

    sign_in @dana
    patch "/admin/users/#{@dana.id}", params: { user: { approves_changes: "1" } }
    patch "/admin/preferences", params: { user: { name: "Dana", approves_changes: "1" } }
    assert_not @dana.reload.approves_changes
    get "/admin/preferences/edit"
    assert_select "#user_approves_changes", 0
  end

  test "somebody ticked can approve, their own changes as well" do
    [change(@walk, by: @dana, title: "One"), change(@walk, by: @tia, body: "Two")].each do |made|
      sign_in @tia
      approve made
      assert_equal "approved", made.reload.state
    end
    assert_equal %w[One Two], [@walk.reload.title, body(@walk)]
  end

  test "nor a change to a part that only administrators and designers can change, or undoing one" do
    group = RadiantReader::Group.create!(name: "North")
    lee = user("lee", approves_changes: true)
    RadiantReader::Reader.for_user(lee).groups << group
    north = page("North", parent: @home, body: "Meet here.", sidebar: "Officers").tap { _1.update!(owning_group: group) }
    north.parts.find_by!(name: "sidebar").update!(admins_only: true)
    made = change(north, by: @dana, sidebar: "New officers")
    made.update!(wanted: made.wanted.deep_merge("part:sidebar" => { "admins_only" => true }))
    sign_in lee
    approve made
    assert_equal ["Officers", "waiting"], [body(north, "sidebar"), made.reload.state]
    sign_in @admin
    approve made
    assert_equal ["New officers", "approved"], [body(north, "sidebar"), made.reload.state]
    sign_in lee
    put "/admin/changes/#{made.id}/put_back", params: { seen: made.undo_merge.fingerprint }
    put "/admin/changes/#{made.id}/undo", params: { seen: made.undo_merge.fingerprint }
    assert_equal ["New officers", "approved"], [body(north, "sidebar"), made.reload.state]
    other = change(north, by: @dana, body: "Meet there.")
    approve other
    assert_equal ["Meet there.", "New officers"], [body(north), body(north, "sidebar")]
  end

  test "somebody limited to their group's pages approves only those, and nothing they couldn't do" do
    group = RadiantReader::Group.create!(name: "North")
    lee = user("lee", approves_changes: true)
    RadiantReader::Reader.for_user(lee).groups << group
    north = page("North", parent: @home, body: "Meet here.").tap { _1.update!(owning_group: group) }
    inside, outside, tagged = change(north, by: @dana, body: "Meet there."), change(@walk, by: @dana, title: "Mine"), change(north, by: @dana, extra: "<r:title />")
    sign_in lee
    get "/admin/changes"
    assert_equal [inside, tagged].map { "change_#{_1.id}" }, css_select("tr[id^=change_]").map { _1["id"] }
    assert_match(/Changes \(2\)/, response.body)
    put "/admin/changes/#{outside.id}/approve", params: { seen: outside.merge.fingerprint }
    assert_response :not_found
    approve inside
    approve tagged
    assert_equal ["Meet there.", "waiting", "Walk"], [body(north), tagged.reload.state, @walk.reload.title]
    follow_redirect!
    assert_select "#error", /administrator has to decide/

    # Nor their own change to a page that isn't their group's any more.
    own = change(@walk, by: lee, title: "Mine")
    put "/admin/changes/#{own.id}/approve", params: { seen: own.merge.fingerprint }
    assert_response :forbidden
  end

  test "only an administrator decides about the fields that say who a group's admins are" do
    # As the membership manager has it, which isn't loaded here.
    limits = Module.new { def self.access_field?(name) = name == "secretary_reader_id" }
    stub_const(Object, :RadiantMembershipManager, Module.new.tap { |m| m.const_set(:Admin, Module.new.tap { _1.const_set(:AccessFieldLimits, limits) }) }, exists: false) do
      made = change(@walk, by: @admin)
      made.update!(wanted: made.wanted.merge("field:secretary_reader_id" => { "name" => "secretary_reader_id", "content" => "7" }))
      sign_in @tia
      approve made
      assert_equal ["waiting", []], [made.reload.state, @walk.reload.fields.to_a]
      sign_in @admin
      approve made
      assert_equal ["7"], @walk.reload.fields.map(&:content)
      sign_in @tia
      get "/admin/changes/#{made.id}/undo"
      put "/admin/changes/#{made.id}/undo", params: { seen: seen }
      assert_equal ["7"], @walk.reload.fields.map(&:content)
    end
  end

  test "somebody limited to their group's pages asks for those" do
    asking "limited"
    group = RadiantReader::Group.create!(name: "North")
    lee = user("lee")
    RadiantReader::Reader.for_user(lee).groups << group
    north = page("North", parent: @home, body: "Meet here.").tap { _1.update!(owning_group: group) }
    sign_in lee
    fields = form("/admin/pages/#{north.id}/edit")
    send_form north, fields.merge(part_field(fields, "body") => "Meet there."), commit: "Save Changes"
    assert_equal ["Meet here.", "later"], [body(north), newest.state]
    patch "/admin/pages/#{@walk.id}", params: { page: { title: "Mine" }, drafts: "send", drafts_base: fields["drafts_base"] }
    assert_equal ["Walk", 1], [@walk.reload.title, RadiantDrafts::Change.count]
  end

  test "settings are for administrators" do
    [@dana, @tia].each do |somebody|
      sign_in somebody
      get "/admin/changes/settings"
      assert_response :redirect
      patch "/admin/changes/settings", params: { who_asks: "everybody", keep: "3" }
      assert_equal "nobody", RadiantDrafts.who_asks
      get "/admin/changes"
      assert_select "a[href='/admin/changes/settings']", 0
    end
    sign_in @admin
    get "/admin/changes"
    assert_select "a[href='/admin/changes/settings']"
    get "/admin/changes/settings"
    assert_select "input[name=who_asks][value=nobody][checked]"
    assert_select "input[name=emails][checked]"
    assert_equal %w[Admin Tia], css_select("#change_settings li a").map(&:text)
    patch "/admin/changes/settings", params: { who_asks: "everybody", keep: "3" }
    assert_equal ["everybody", false, 3], [RadiantDrafts.who_asks, RadiantDrafts.emails?, RadiantDrafts.keep]
    ["0", "-1", "lots", ""].each do |keep|
      patch "/admin/changes/settings", params: { who_asks: "nobody", keep: keep }
      assert_response :unprocessable_entity
    end
    patch "/admin/changes/settings", params: { who_asks: "rubbish", keep: "3" }
    assert_equal ["everybody", 3], [RadiantDrafts.who_asks, RadiantDrafts.keep]
  end

  test "emails when a change is sent, and when it's decided" do
    Radiant::Config["email.address"] = "site@example.nz"
    Radiant::Config["site.host"] = "https://club.example.nz"
    sign_in @dana
    fields = form("/admin/pages/#{@walk.id}/edit").merge("page[title]" => "Tree\u2028walk")
    send_form @walk, fields, drafts: "later"
    assert_empty emails
    put "/admin/changes/#{newest.id}/send_for_approval"
    email = ActionMailer::Base.deliveries.first
    assert_equal [["site@example.nz"], "A change to Walk is waiting"], [email.from, email.subject]
    assert_match(%r{http://club.example.nz/admin/changes/#{newest.id}$}, email.body.to_s)
    assert_match(/Dana has sent a change to “Walk”/, email.body.decoded.force_encoding("UTF-8"))
    assert_equal [["admin@example.nz"], ["tia@example.nz"]], emails.map(&:first).sort

    # Not again when it's altered while it waits.
    send_form @walk, form("/admin/pages/#{@walk.id}/edit?change=#{newest.id}").merge("page[title]" => "Walks"), drafts: "send"
    assert_empty emails
    sign_in @tia
    put "/admin/changes/#{newest.id}/decline", params: { decision: "Not <yet> & why" }
    email = ActionMailer::Base.deliveries.first
    assert_match(/Not <yet> & why/, email.body.decoded)
    assert_equal [[["dana@example.nz"], "Your change to Walk was turned down"]], emails

    made = change(@walk, by: @dana, title: "Tree walk")
    approve made
    assert_equal [[["dana@example.nz"], "Your change to Tree walk was approved"]], emails
    approve change(@walk, by: @tia, title: "My own")
    assert_empty emails
  end

  test "emails go only to people who can approve that page, and can be turned off" do
    user("lee", approves_changes: true)
    user("noaddress", admin: true).update_columns(email: nil)
    sign_in @dana
    send_form @walk, form("/admin/pages/#{@walk.id}/edit").merge("page[title]" => "One"), drafts: "send"
    assert_equal [["admin@example.nz"], ["tia@example.nz"]], emails.map(&:first).sort
    Radiant::Config[RadiantDrafts::EMAILS] = "false"
    send_form @walk, form("/admin/pages/#{@walk.id}/edit").merge("page[title]" => "Two"), drafts: "send"
    sign_in @admin
    approve newest
    assert_empty emails
  end

  test "an email that can't be sent doesn't lose the change" do
    sign_in @dana
    RadiantDrafts::ChangeMailer.stub(:sent, ->(*) { raise IOError }) do
      send_form @walk, form("/admin/pages/#{@walk.id}/edit").merge("page[title]" => "One"), drafts: "send"
    end
    assert_redirected_to "/admin/changes/#{newest.id}"
    assert_equal "waiting", newest.state
  end
end
