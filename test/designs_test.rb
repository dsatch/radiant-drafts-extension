require "test_helper"

# Changes to layouts, snippets, stylesheets and scripts.
class DesignsTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @dana, @tia, @lee = user("admin", admin: true), user("dana", designer: true), user("tia", approves_changes: true), user("lee")
    @layout = Layout.create!(name: "Main", content: "<head><r:stylesheet slug=\"site.css\" as=\"link\" /></head>MAIN <r:snippet name=\"menu\" /> <r:content />")
    @other = Layout.create!(name: "Other", content: "OTHER <r:content />")
    @snippet = Snippet.create!(name: "menu", content: "Old menu")
    @home = page("Home", body: "Welcome").tap { _1.update!(layout: @layout) }
    @walk = page("Walk", parent: @home, body: "Sunday")
    @plain = page("Plain", parent: @home, body: "No menu").tap { _1.update!(layout: @other) }
    @draft = page("Hidden", parent: @home, status: 1, published_at: nil, body: "x")
    [StylesheetPage, JavascriptPage].each(&:create_root)
    @style, @script = sheet(StylesheetPage, "site.css", "body { color: red } a { background: url(tree.png) }"), sheet(JavascriptPage, "site.js", "alert(1)")
    asking "everybody"
    sign_in @dana
  end

  def sheet(kind, slug, content)
    kind.new_with_defaults.tap { |sheet| sheet.slug = slug; sheet.parts.first.content = content; sheet.save! }
  end

  def show(path) = get(path) && response.body

  # Everything there is to change: [the address of its forms, what it's called there, its text's field, the record].
  def designs
    { "layout" => ["layouts", "layout", "layout[content]", @layout], "snippet" => ["snippets", "snippet", "snippet[content]", @snippet],
      "stylesheet" => ["styles", "stylesheet_page", "stylesheet_page[parts_attributes][0][content]", @style],
      "javascript" => ["scripts", "javascript_page", "javascript_page[parts_attributes][0][content]", @script] }
  end

  def content(record) = record.class.find(record.id).then { _1.is_a?(Page) ? body(_1) : _1.content }

  test "each kind can be changed, edited again, approved and undone" do
    designs.each do |kind, (address, _, field, record)|
      sign_in @dana
      was = content(record)
      fields = form("/admin/#{address}/#{record.id}/edit")
      assert_select "#has_to_ask"
      # Return in a box presses the first button.
      patch "/admin/#{address}/#{record.id}", params: fields.except("_method").merge(field => "One\r\nTwo", "commit" => "Save Changes")
      made = newest
      assert_equal [kind, "later", record.id, 1], [made.kind, made.state, made.subject_id, made.merge.changed.size], kind
      assert_equal was, content(record), kind

      fields = form("/admin/#{address}/#{record.id}/edit?change=#{made.id}")
      assert_equal "One\r\nTwo", fields[field], kind
      patch "/admin/#{address}/#{record.id}", params: fields.except("_method").merge(field => "Three", "drafts" => "send")
      assert_equal ["waiting", 1], [made.reload.state, RadiantDrafts::Change.where(kind: kind).count]
      assert_equal was, content(record), kind
      get "/admin/#{address}/#{record.id}/edit"
      assert_select ".drafts-notice", /waiting for approval/

      sign_in @admin
      get "/admin/changes"
      assert_select "#change_#{made.id}"
      approve made
      assert_equal ["approved", "Three"], [made.reload.state, content(record)], kind
      get "/admin/changes/#{made.id}/undo"
      put "/admin/changes/#{made.id}/undo", params: { seen: seen }
      assert_equal ["undone", was], [made.reload.state, content(record)], kind
    end
  end

  test "each kind can be new, and undoing takes it away unless it's been used" do
    designs.each do |kind, (address, key, field, record)|
      sign_in @dana
      model = record.class
      count = model.count
      name = model < Page ? "#{key}[slug]" : "#{key}[name]"
      fields = form("/admin/#{address}/new").merge(name => "fresh", field => "New words")
      post "/admin/#{address}", params: fields.merge("drafts" => "later")
      made = newest
      assert_equal [nil, "fresh", "later", count], [made.subject_id, made.title, made.state, model.count], kind
      fields = form("/admin/#{address}/new?change=#{made.id}")
      assert_equal "New words", fields[field], kind
      post "/admin/#{address}", params: fields.merge(field => "Newer words", "drafts" => "send")
      assert_equal "waiting", made.reload.state
      get "/admin/changes/#{made.id}"
      assert_response :success

      sign_in @admin
      get "/admin/changes"
      assert_select "#change_#{made.id}", /fresh/
      approve made
      there = model.find(made.reload.subject_id)
      assert_equal "Newer words", content(there), kind
      assert_equal count + 1, model.count

      get "/admin/changes/#{made.id}/undo"
      using = case kind
              when "layout" then @draft.update!(layout: there)
              when "snippet" then @other.update!(content: "<r:snippet name='fresh' />")
              else @other.update!(content: "<r:#{kind} name=\"fresh\" as=\"link\" />")
              end
      assert using
      put "/admin/changes/#{made.id}/undo", params: { seen: seen }
      assert_match(/altered or used since/, flash[:error])
      assert model.exists?(there.id), kind
      @draft.update!(layout: nil)
      @other.update!(content: "OTHER <r:content />")
      put "/admin/changes/#{made.id}/undo", params: { seen: made.reload.undo_merge.fingerprint }
      assert_equal ["undone", count], [made.reload.state, model.count], kind
      get "/admin/changes/#{made.id}"
      assert_select "h1", "fresh"
    end
  end

  test "a name that's taken, and one that's been taken since" do
    post "/admin/layouts", params: form("/admin/layouts/new").merge("layout[name]" => "Main", "drafts" => "send")
    assert_response :unprocessable_entity
    assert_equal 0, RadiantDrafts::Change.count
    post "/admin/layouts", params: form("/admin/layouts/new").merge("layout[name]" => "Wide", "drafts" => "send")
    Layout.create!(name: "Wide")
    sign_in @admin
    approve newest
    assert_match(/can't be saved like this/, flash[:error])
    assert_equal ["waiting", 1], [newest.state, Layout.where(name: "Wide").count]
  end

  test "only designers and administrators decide about them" do
    made = change(@layout, by: @dana, content: "Mine")
    [@tia, @lee].each do |somebody|
      sign_in somebody
      get "/admin/changes"
      assert_select "#change_#{made.id}", 0
      get "/admin/changes/#{made.id}"
      assert_response :not_found
      put "/admin/changes/#{made.id}/approve", params: { seen: made.merge.fingerprint }
      assert_response :not_found
      assert_not RadiantDrafts.can_decide?(somebody, @layout)
    end
    @dana.update!(approves_changes: true)
    sign_in @dana
    approve made
    assert_equal "Mine", @layout.reload.content
  end

  test "somebody who's neither can't reach the forms to ask" do
    sign_in @lee
    designs.each_value do |address, _, field, record|
      patch "/admin/#{address}/#{record.id}", params: { field => "Mine", drafts: "send" }
      assert_redirected_to %r{/admin/pages}
    end
    assert_equal 0, RadiantDrafts::Change.count
  end

  test "somebody who doesn't have to ask can still save, or send a change" do
    sign_in @admin
    fields = form("/admin/layouts/#{@layout.id}/edit")
    assert_select "#has_to_ask", 0
    patch "/admin/layouts/#{@layout.id}", params: fields.except("_method").merge("layout[content]" => "A")
    assert_equal ["A", 0], [@layout.reload.content, RadiantDrafts::Change.count]
    post "/admin/layouts", params: form("/admin/layouts/new").merge("layout[name]" => "Wide")
    assert Layout.exists?(name: "Wide")
    patch "/admin/layouts/#{@layout.id}", params: form("/admin/layouts/#{@layout.id}/edit").except("_method").merge("layout[content]" => "B", "drafts" => "send")
    assert_equal ["A", "waiting"], [@layout.reload.content, newest.state]
  end

  test "the pages a design affects" do
    affected = ->(design) { RadiantDrafts::Affected.new(design).pages.map(&:title) }
    assert_equal %w[Home Walk], affected[@layout]
    assert_equal %w[Plain], affected[@other]
    assert_equal %w[Home Walk], affected[@snippet]
    assert_equal %w[Home Walk], affected[@style]
    assert_empty affected[@script]
    inner = Snippet.create!(name: "menu-links", content: "x")
    assert_empty affected[inner]
    @snippet.update!(content: "<r:snippet name='menu-links' />")
    @plain.parts.first.update!(content: "<script src=\"/js/site.js\"></script> <r:snippet\n name = \"menu-links\"/>")
    assert_equal %w[Home Plain Walk], affected[inner]
    assert_equal %w[Plain], affected[@script]
    @other.update!(content: "<r:inside_layout name='Main'>x</r:inside_layout>")
    assert_equal %w[Home Plain Walk], affected[@layout]

    made = change(@snippet, by: @dana, content: "<script>x</script>", name: "nav")
    sign_in @admin
    get "/admin/changes/#{made.id}"
    assert_select ".affected summary", "It's used by 3 pages on the site"
    assert_select ".look li", /stops working/
    assert_select ".look li", /script/i
  end

  test "a design's preview shows one of its pages with the change, and saves nothing" do
    was = [@layout, @snippet, @style].map { content(_1) }
    sign_in @admin
    menu, layout = change(@snippet, by: @dana, content: "New menu"), change(@layout, by: @dana, content: "WIDE <r:content />")
    preview = ->(made, **on) { get("/admin/changes/#{made.id}/preview", params: on) && response.body }
    assert_match(/MAIN New menu Welcome/, preview[menu])
    assert_match(/MAIN New menu Sunday/, preview[menu, on: @walk.id])
    assert_match(/Welcome/, preview[menu, on: @draft.id], "only a page that uses it")
    assert_match(/\AWIDE Welcome/, preview[layout])
    assert_match(/\Asandbox/, response.headers["Content-Security-Policy"])

    colours = change(@style, by: @dana, body: "body { color: blue } a { background: url(tree.png) } b { background: url('/x.png') } </style><b>")
    text = preview[colours]
    assert_match(%r{<style>body \{ color: blue \} a \{ background: url\(/css/tree.png\) \} b \{ background: url\('/x.png'\) \} <\\/style><b></style>}, text)
    assert_no_match(/<link/, text)
    assert_match(/no page on the site/, preview[change(@script, by: @dana, body: "alert(2)")])
    assert_equal was, [@layout, @snippet, @style].map { content(_1) }
    # And for its author, who can't save designs.
    sign_in @dana
    assert_match(/New menu/, preview[menu])
  end

  test "JSON is refused, and nobody else's change can be opened from another design" do
    patch "/admin/layouts/#{@layout.id}.json", params: { layout: { content: "Mine" } }
    assert_response :forbidden
    post "/admin/layouts.json", params: { layout: { name: "Mine" } }
    assert_response :forbidden
    theirs = change(@snippet, by: @admin, content: "x")
    mine = change(@snippet, by: @dana, content: "y")
    ["/admin/snippets/#{@snippet.id}/edit?change=#{theirs.id}", "/admin/layouts/#{@layout.id}/edit?change=#{mine.id}", "/admin/snippets/new?change=#{mine.id}"].each do |address|
      get address
      assert_no_match(/id="editing_change"/, response.body, address)
    end
    assert_equal 0, Layout.where(name: "Mine").count
  end
end
