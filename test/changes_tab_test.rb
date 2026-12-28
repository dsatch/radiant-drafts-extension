require "test_helper"

# The Changes tab: who sees what, and deciding.
class ChangesTabTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @tane, @mere = user("admin", admin: true), user("tane"), user("mere")
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "<p>First Sunday.</p>", sidebar: "Hats")
    @change = change(@walk, by: @tane, body: "<p>Second Sunday.</p>")
    @at = "/admin/changes/#{@change.id}"
  end

  def tab = css_select("#navigation a").map(&:text).find { _1.start_with?("Changes") }

  test "it needs a login" do
    ["/admin/changes", @at, "#{@at}/preview", "#{@at}/undo"].each do |address|
      get address
      assert_redirected_to "/admin/login"
    end
    put "#{@at}/approve"
    assert_equal ["<p>First Sunday.</p>", "waiting"], [body(@walk), @change.reload.state]
  end

  test "people see their own, and an approver sees all that were sent" do
    change(@walk, by: @mere, state: "later", title: "Mine")
    sign_in @admin
    get "/admin/changes"
    assert_select "#change_#{@change.id}"
    assert_select "tr[id^=change_]", 1
    assert_equal "Changes (1)", tab
    assert_select "#navigation li.current a", "Changes (1)"
    sign_in @mere
    get "/admin/changes"
    assert_equal ["Changes", 1], [tab, css_select("tr[id^=change_]").size]
    get @at
    assert_response :not_found
    get "#{@at}/preview"
    assert_response :not_found
  end

  test "approving, then undoing" do
    sign_in @admin
    get @at
    assert_select "body.reversed", 0
    assert_select ".marked del", "First"
    assert_select ".marked ins", "Second"
    approve @change
    assert_redirected_to @at
    assert_equal "<p>Second Sunday.</p>", body(@walk)
    get "/walk"
    get @at
    assert_select ".marked ins", "Second"
    get "#{@at}/undo"
    assert_select ".marked ins", "First"
    put "#{@at}/undo", params: { seen: seen }
    assert_equal ["<p>First Sunday.</p>", "undone"], [body(@walk), @change.reload.state]
    get @at
    assert_response :success
    assert_select "#state", /Undone/
    get "#{@at}/undo"
    assert_redirected_to @at
  end

  test "only an administrator decides, even about their own change" do
    [@tane, @mere, user("dana", designer: true)].each do |somebody|
      sign_in somebody
      %w[approve decline undo].each { |what| put "#{@at}/#{what}", params: { seen: @change.merge.fingerprint } }
      assert_equal ["<p>First Sunday.</p>", "waiting"], [body(@walk), @change.reload.state]
    end
    sign_in @tane
    get @at
    assert_select "#decide button, #decline, input[type=radio][name^=choices]", 0
    assert_no_match(/>Approve</, response.body)
  end

  test "somebody can't decide on something they weren't shown" do
    sign_in @admin
    get @at
    was_shown = seen
    @change.update!(wanted: @change.wanted.merge("title" => "Surprise"))
    put "#{@at}/approve", params: { seen: was_shown }
    follow_redirect!
    assert_select "#error", /altered since you opened this/
    assert_equal ["Walk", "waiting"], [@walk.reload.title, @change.reload.state]
  end

  test "choosing where both have changed" do
    @walk.parts.find_by(name: "body").update!(content: "<p>Third Sunday.</p>")
    sign_in @admin
    approve @change
    follow_redirect!
    assert_select "#error", /Choose which/
    assert_select "#view_side", 0
    assert_match(/view_marked/, css_select("button[form=decide]").first["onclick"])
    assert_equal ["choices[part:body]"], css_select("#decide input[type=radio][name^=choices]").map { _1["name"] }.uniq
    approve @change, choices: { "part:body" => "change" }
    assert_equal "<p>Second Sunday.</p>", body(@walk)
  end

  test "turning down, with a reason its author can read" do
    sign_in @admin
    put "#{@at}/decline", params: { decision: "Not <b>yet</b>" }
    assert_equal ["declined", "<p>First Sunday.</p>"], [@change.reload.state, body(@walk)]
    put "#{@at}/approve", params: { seen: @change.merge.fingerprint }
    assert_equal "<p>First Sunday.</p>", body(@walk)
    sign_in @tane
    get @at
    assert_select "#state", /Not <b>yet<\/b>/
  end

  test "an author can take a change back, send it and discard it, and nobody else can" do
    sign_in @admin
    put "#{@at}/take_back"
    delete @at
    assert_equal "waiting", @change.reload.state
    sign_in @tane
    put "#{@at}/take_back"
    assert_equal "later", @change.reload.state
    put "#{@at}/send_for_approval"
    assert_equal "waiting", @change.reload.state
    delete @at
    assert_empty RadiantDrafts::Change.all
    decided = change(@walk, by: @tane, title: "B")
    sign_in @admin
    approve decided
    sign_in @tane
    delete "/admin/changes/#{decided.id}"
    assert_equal "approved", decided.reload.state
  end

  test "an address that's been taken is explained" do
    taken = change(@walk, by: @tane, slug: "taken")
    page("Taken", parent: @home)
    sign_in @admin
    approve taken
    follow_redirect!
    assert_select "#error", /can't be saved like this/
    assert_equal "walk", @walk.reload.slug
  end

  test "words in a change are shown as words" do
    nasty = "</div><script>alert(1)</script>"
    made = change(@walk, by: @tane, title: nasty, body: nasty)
    made.update!(note: nasty, author_name: nasty.first(100))
    made.update!(wanted: made.wanted.merge("part:#{nasty}" => { "name" => nasty, "filter_id" => nil, "content" => "x" }))
    sign_in @admin
    ["/admin/changes", "/admin/changes/#{made.id}", "/admin/pages/#{@walk.id}/edit", "/admin/pages/#{@walk.id}/edit?change=#{made.id}"].each do |address|
      get address
      assert_response :success
      assert_no_match(/<script>alert/, response.body, address)
    end
    approve made
    get "/admin/changes/#{made.id}/undo"
    assert_no_match(/<script>alert/, response.body)
  end

  test "the preview draws the page with the change, saves nothing, and is closed off" do
    @change.update!(wanted: @change.wanted.merge("title" => "Tree walk", "part:body" => { "name" => "body", "filter_id" => nil, "content" => "<r:title />: <script>alert(1)</script> <r:content part=\"sidebar\" />" }))
    was = snapshot(@walk)
    sign_in @admin
    get @at
    assert_select "iframe[sandbox='allow-same-origin'][src='#{@at}/preview']"
    get "#{@at}/preview"
    assert_response :success
    assert_match(/\ATree walk: .* Hats\z/, response.body)
    rules = response.headers["Content-Security-Policy"]
    assert_match(/\Asandbox allow-same-origin;/, rules)
    assert_match(/script-src 'none'/, rules)
    assert_no_match(/allow-scripts|allow-forms|allow-popups|allow-top/, rules)
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal was, snapshot(@walk)
    assert_equal ["Walk", 0], @walk.reload.then { [_1.title, _1.lock_version] }
  end

  test "a preview that fails says so, and is closed off as well" do
    sign_in @admin
    RadiantDrafts::Snapshot.stub(:apply, ->(*) { raise "no" }) { get "#{@at}/preview" }
    assert_equal "This page can't be previewed.", response.body
    assert_match(/\Asandbox/, response.headers["Content-Security-Policy"])
  end
end
