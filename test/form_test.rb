require "test_helper"

# Making a change on the page form.
class FormTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @tane, @mere = user("admin", admin: true), user("tane", designer: true), user("mere", designer: true)
    @layout = Layout.create!(name: "Plain", content: "<r:content />")
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, published_at: Time.zone.local(2026, 3, 1, 15, 30), body: "<p>First Sunday.</p>\n\n<p>Bring a hat.</p>", sidebar: "Hats", fields: { Keywords: "trees" })
    @address = "/admin/pages/#{@walk.id}/edit"
    @was = snapshot(@walk)
    sign_in @tane
  end

  test "the form has the buttons, and a new page's doesn't" do
    get @address
    assert_select "#drafts_buttons button", 2
    assert_match(/Enter.*preventDefault/, css_select("#drafts_note").first["onkeydown"])
    assert_equal ["Save for later", "Send for approval"], css_select("#drafts_buttons button").map(&:text)
    get "/admin/pages/#{@home.id}/children/new"
    assert_response :success
    assert_select "#drafts_buttons, input[name=drafts_base]", 0
  end

  test "sending the form as it is makes no change" do
    send_form @walk, form(@address), drafts: "send"
    assert_response :unprocessable_entity
    assert_select "#error", /haven't changed anything/
    assert_empty RadiantDrafts::Change.all
    assert_equal @was, snapshot(@walk)
  end

  test "a change is kept with only what was altered, and the page isn't touched" do
    fields = form(@address)
    fields["page[title]"] = "Tree walk"
    fields[part_field(fields, "body")] = "<p>Second Sunday.</p>\r\n\r\n<p>Bring a hat.</p>"
    fields["page[layout_id]"] = @layout.id
    send_form @walk, fields, drafts: "send", drafts_note: "  It has moved. "
    assert_redirected_to "/admin/changes/#{newest.id}"
    assert_equal ["waiting", "Tane", "It has moved."], [newest.state, newest.author_name, newest.note]
    assert_equal %w[title layout_id part:body], newest.merge.changed
    assert_equal "<p>Second Sunday.</p>\n\n<p>Bring a hat.</p>", newest.wanted["part:body"]["content"]
    assert_equal @was, snapshot(@walk)
    assert_equal 0, @walk.reload.lock_version
  end

  test "parts and fields added and removed on the form" do
    fields = form(@address)
    fields[part_field(fields, "sidebar", "_destroy")] = "1"
    fields.merge!("page[parts_attributes][7][name]" => "extra", "page[parts_attributes][7][filter_id]" => "", "page[parts_attributes][7][content]" => "New")
    send_form @walk, fields, drafts: "later"
    assert_equal ["later", nil], [newest.state, newest.sent_at]
    assert_equal %w[part:extra part:sidebar], newest.merge.changed.sort

    # Opening it again shows it as it was left, and saving it again keeps it.
    fields = form("#{@address}?change=#{newest.id}")
    assert_equal %w[body extra], css_select("#pages .page").map { _1["data-caption"] }.sort
    fields["page[title]"] = "Tree walk"
    send_form @walk, fields, drafts: "send"
    assert_equal 1, RadiantDrafts::Change.count
    assert_equal ["waiting", %w[part:extra part:sidebar title]], [newest.state, newest.merge.changed.sort]
    assert_equal @was, snapshot(@walk)
  end

  test "a form with a change open never saves the live page, whichever button is pressed" do
    made = change(@walk, by: @tane, state: "later", title: "Tree walk")
    fields = form("#{@address}?change=#{made.id}")
    assert_equal "Tree walk", fields["page[title]"]
    send_form @walk, fields.merge("page[title]" => "Long walk"), commit: "Save Changes"
    assert_equal ["Walk", "Long walk"], [@walk.reload.title, made.reload.wanted["title"]]
    send_form @walk, fields.merge("page[title]" => "Longer walk"), continue: "Save and Continue Editing"
    assert_equal ["Walk", "Longer walk"], [@walk.reload.title, made.reload.wanted["title"]]
  end

  test "Radiant's own buttons work as before" do
    send_form @walk, form(@address).merge("page[title]" => "Tree walk"), commit: "Save Changes"
    assert_redirected_to "/admin/pages"
    assert_equal "Tree walk", @walk.reload.title
    assert_empty RadiantDrafts::Change.all
  end

  test "a live edit made while the form was open is seen, not overwritten" do
    fields = form(@address)
    fields["page[title]"] = "Tree walk"
    fields[part_field(fields, "body")] = "<p>Second Sunday.</p>"
    @walk.parts.find_by(name: "body").update!(content: "<p>Third Sunday.</p>")
    @walk.parts.find_by(name: "sidebar").destroy
    @walk.parts.create!(name: "notes", content: "New")
    send_form @walk, fields, drafts: "send"
    merge = newest.merge
    assert_equal [%w[title part:body], ["part:body"]], [merge.changed, merge.clashes]

    # Editing it shows what's on the site now, and settles the clash.
    fields = form("#{@address}?change=#{newest.id}")
    assert_select "#editing_change pre", "<p>Third Sunday.</p>"
    fields[part_field(fields, "body")] = "<p>Second and third Sundays.</p>"
    send_form @walk, fields, drafts: "send"
    assert_equal [%w[title part:body], []], newest.merge.then { [_1.changed, _1.clashes] }
  end

  test "what decides who may see or edit the page isn't included" do
    group = RadiantReader::Group.create!(name: "Members")
    fields = form(@address).merge("page[title]" => "Tree walk", "page[group_ids][]" => group.id, "page[group_id]" => group.id, "page[parent_id]" => "", "page[created_by_id]" => @mere.id)
    send_form @walk, fields, drafts: "send"
    assert_equal ["title"], newest.merge.changed
    sign_in @admin
    approve newest
    @walk.reload
    assert_equal ["Tree walk", [], nil, @home.id, nil], [@walk.title, @walk.group_ids, @walk.group_id, @walk.parent_id, @walk.created_by_id]
  end

  test "another page's parts can't be reached" do
    fields = form(@address)
    fields["page[parts_attributes][9][id]"] = @home.parts.first.id
    fields["page[parts_attributes][9][name]"] = "extra"
    fields["page[parts_attributes][9][page_id]"] = @home.id
    fields["page[parts_attributes][9][content]"] = "Mine"
    send_form @walk, fields, drafts: "send"
    sign_in @admin
    approve newest
    assert_equal ["Welcome", "Mine"], [body(@home), body(@walk, "extra")]
  end

  test "a page that wouldn't save comes back with its words" do
    send_form @walk, form(@address).merge("page[title]" => "", "page[breadcrumb]" => "New crumb"), drafts: "send", drafts_note: "Why"
    assert_response :unprocessable_entity
    assert_select "input[name='page[breadcrumb]'][value='New crumb']"
    assert_select "input[name=drafts_note][value=Why]"
    assert_empty RadiantDrafts::Change.all
  end

  test "the record of the page as it was opened can't be made up" do
    fields = form(@address).merge("page[title]" => "Tree walk")
    signature = fields["drafts_base"].split("--").last
    made_up = [Zlib.deflate(@was.merge("title" => "Tree").to_json)].pack("m0")
    forged = "#{[made_up.to_json].pack("m0")}--#{signature}"
    ["", "rubbish", fields["drafts_base"].reverse, forged].each do |base|
      send_form @walk, fields.merge("drafts_base" => base), drafts: "send"
      assert_response :unprocessable_entity
    end
    assert_empty RadiantDrafts::Change.all
  end

  test "nobody opens somebody else's change, apart from an approver once it's sent" do
    later, sent = change(@walk, by: @mere, state: "later", title: "A"), change(@walk, by: @mere, title: "B")
    [later, sent].each do |made|
      get "#{@address}?change=#{made.id}"
      assert_redirected_to "/admin/pages"
      send_form @walk, { "page[title]" => "Mine", "drafts_change" => made.id }, drafts: "send"
      assert_redirected_to "/admin/pages"
    end
    sign_in @admin
    get "#{@address}?change=#{later.id}"
    assert_redirected_to "/admin/pages"
    fields = form("#{@address}?change=#{sent.id}")
    assert_select "#drafts_buttons button", text: "Save these edits", count: 1
    send_form @walk, fields.merge("page[title]" => "C"), drafts: "later", drafts_note: "Not mine to alter"
    assert_match(/Your edits are saved/, flash[:notice])
    sent.reload
    assert_equal ["C", "waiting", "Mere", "Admin", nil], [sent.wanted["title"], sent.state, sent.author_name, sent.edited_by_name, sent.note]
    assert_equal %w[A Walk], [later.reload.wanted["title"], @walk.reload.title]
  end

  test "a change that's been decided on can't be altered" do
    made = change(@walk, by: @tane, title: "Tree walk")
    fields = form("#{@address}?change=#{made.id}")
    made.decline(@admin, "No")
    [@tane, @admin].each do |somebody|
      sign_in somebody
      get "#{@address}?change=#{made.id}"
      assert_redirected_to "/admin/pages"
      send_form @walk, fields.merge("page[title]" => "Long walk"), drafts: "send"
      assert_redirected_to "/admin/pages"
    end
    assert_equal ["Tree walk", "declined", "Walk"], [made.reload.wanted["title"], made.state, @walk.reload.title]
  end

  test "the form says when a change is waiting" do
    change(@walk, by: @mere, title: "B")
    change(@walk, by: @mere, state: "later", title: "C")
    get @address
    assert_equal ["Mere has a change to this page waiting for approval."], css_select(".drafts-notice").map { _1.text.squish }
    sign_in @admin
    get @address
    assert_select ".drafts-notice a", "See it"
  end
end
