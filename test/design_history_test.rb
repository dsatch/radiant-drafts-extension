require "test_helper"

# The history of layouts, snippets, stylesheets and scripts.
class DesignHistoryTest < ActionDispatch::IntegrationTest
  Version = RadiantDrafts::SavedVersion

  setup do
    @dean, @dana, @lee = user("dean", admin: true), user("dana", designer: true), user("lee")
    @layout = Layout.create!(name: "Main", content: "LAYOUT <r:snippet name=\"menu\" /> <r:content />")
    @snippet = Snippet.create!(name: "menu", content: "Old menu")
    @home = page("Home", body: "Welcome").tap { _1.update!(layout: @layout) }
    [StylesheetPage, JavascriptPage].each(&:create_root)
    @style, @script = sheet(StylesheetPage, "site.css", "body { color: red }"), sheet(JavascriptPage, "site.js", "alert(1)")
    sign_in(@dana)
  end

  def sheet(kind, slug, content)
    kind.new_with_defaults.tap { |sheet| sheet.slug = slug; sheet.parts.first.content = content; sheet.save! }
  end

  # The address of each kind's forms, its text's field, and one of it.
  def designs
    { "layout" => ["layouts", "layout[content]", @layout], "snippet" => ["snippets", "snippet[content]", @snippet],
      "stylesheet" => ["styles", "stylesheet_page[parts_attributes][0][content]", @style],
      "javascript" => ["scripts", "javascript_page[parts_attributes][0][content]", @script] }
  end

  def content(record) = record.class.find(record.id).then { _1.is_a?(Page) ? body(_1) : _1.content }
  def versions(record) = Version.about(record).order(:id)
  def send_design(address, record, fields, **extra) = patch("/admin/#{address}/#{record.id}", params: fields.except("_method").merge(extra.stringify_keys))
  def fields(address)
    get address
    assert_response :success
    fields_in(css_select("form.edit_layout, form.edit_snippet, form[data-reference-page-class-name-value], form:has(#drafts_buttons)").first)
  end

  test "each kind is kept when it's saved, listed, looked at, put back and deleted" do
    designs.each do |kind, (address, field, record)|
      sign_in(@dana)
      was = content(record)
      history = "/admin/#{address}/#{record.id}/history"
      assert_equal [[kind, "saved", nil]], versions(record).map { [_1.kind, _1.how, _1.altered] }, kind

      send_design(address, record, fields("/admin/#{address}/#{record.id}/edit").merge(field => "New words"))
      assert_response :redirect
      assert_equal ["New words", 2], [content(record), versions(record).count], kind
      get "/admin/#{address}/#{record.id}/edit"
      assert_select "#page_history", /Last saved by Dana.*History \(2\)/, kind
      assert_select "#page_history a[href='#{history}']"

      get history
      assert_select "tbody tr:first-child", /Dana.*contents.*How it is now/m, kind
      first = versions(record).first
      get "#{history}/#{first.id}?compare=now"
      assert_select ".marked", 1
      assert_select "#put_back input[checked]", 1
      item = css_select("#put_back input[checked]").first["value"]

      filled = fields("/admin/#{address}/#{record.id}/edit?#{{ version: first.id, items: [item] }.to_query}")
      assert_select "#going_back", /contents/, kind
      assert_equal [was, "New words"], [filled[field], content(record)], kind
      send_design(address, record, filled)
      assert_equal [was, 3], [content(record), versions(record).count], kind

      delete "#{history}/#{first.id}"
      assert_response :forbidden
      sign_in(@dean)
      get history
      assert_select "#clear_history button", /#{kind == 'javascript' ? 'script' : kind}'s history/
      delete "#{history}/#{first.id}"
      assert_redirected_to history
      delete history
      assert_empty versions(record), kind
      assert_equal was, content(record)
      record.class.find(record.id).then { _1.is_a?(Page) ? _1.parts.first.update!(content: "Again") : _1.update!(content: "Again") }
      assert_equal %w[began saved], versions(record).map(&:how), kind
    end
  end

  test "a save that changes nothing isn't kept" do
    designs.each do |kind, (address, _, record)|
      send_design(address, record, fields("/admin/#{address}/#{record.id}/edit"))
      assert_equal 1, versions(record).count, kind
    end
  end

  test "a preview is on a page that uses it, and a script has none" do
    menu, = versions(@snippet).first
    @snippet.update!(content: "New menu")
    get "/admin/snippets/#{@snippet.id}/history/#{menu.id}"
    assert_select ".affected a[href*='on=#{@home.id}']"
    get "/admin/snippets/#{@snippet.id}/history/#{menu.id}/preview"
    assert_match(/LAYOUT Old menu Welcome/, response.body)
    get "/admin/layouts/#{@layout.id}/history/#{versions(@layout).first.id}/preview?on=#{@home.id}"
    assert_match(/LAYOUT New menu Welcome/, response.body)
    assert_equal "New menu", content(@snippet)
    assert_equal [2, 1], [versions(@snippet).count, versions(@layout).count]

    get "/admin/scripts/#{@script.id}/history/#{versions(@script).first.id}"
    assert_response :success
    assert_select "iframe, #view_preview", 0
  end

  test "a name isn't ticked to begin with" do
    first = versions(@snippet).first
    @snippet.update!(name: "main_menu", content: "New menu")
    get "/admin/snippets/#{@snippet.id}/history/#{first.id}?compare=now"
    assert_equal({ "name" => false, "content" => true }, css_select("#put_back input[type=checkbox]").to_h { [_1["value"], _1["checked"].present?] })
    assert_match(/how pages find it/, response.body)
  end

  test "approved and undone changes say so" do
    asking("everybody")
    change = change(@snippet, by: @dana, content: "Dana's menu")
    change.approve(@dean, seen: change.merge.fingerprint)
    change.reload.undo(@dean, seen: change.undo_merge.fingerprint)
    assert_equal [["saved", nil], %w[approved Dana], %w[undone Dean]], versions(@snippet).map { [_1.how, _1.user_name] }
  end

  test "somebody who has to ask sends it for approval" do
    asking("everybody")
    first = versions(@layout).first
    @layout.update!(content: "New <r:content />")
    filled = fields("/admin/layouts/#{@layout.id}/edit?#{{ version: first.id, items: ["content"] }.to_query}")
    assert_select "#going_back", /send it for approval/
    send_design("layouts", @layout, filled, drafts: "send")
    assert_equal "New <r:content />", content(@layout)
    assert_equal first.contents["content"], newest.wanted["content"]
  end

  test "only for designers and administrators" do
    sign_in(@lee)
    designs.each_value do |address, _, record|
      get "/admin/#{address}/#{record.id}/history"
      assert_response :forbidden
      get "/admin/#{address}/#{record.id}/history/#{versions(record).first.id}/preview"
      assert_response :forbidden
    end
  end

  test "each is found only at its own address, and nothing's mixed up" do
    get "/admin/pages/#{@style.id}/history"
    assert_response :not_found
    get "/admin/scripts/#{@style.id}/history"
    assert_response :not_found
    get "/admin/layouts/#{@layout.id}/history/#{versions(@snippet).first.id}"
    assert_response :not_found
    # Such as a layout and a page of one number, saved together.
    twin = Layout.create!(id: @home.id + 500, name: "Twin", content: "x")
    other = Page.new(title: "Twin", slug: "twin", breadcrumb: "Twin", parent_id: @home.id, status_id: 100).tap { _1.id = twin.id; _1.save! }
    Page.transaction do
      twin.update!(content: "y")
      other.update!(title: "Two")
    end
    assert_equal [["content"], ["title"]], [versions(twin).last.altered, versions(other).last.altered]
  end

  test "deleting one takes its history" do
    @snippet.destroy!
    @style.destroy!
    assert_empty Version.where(kind: "snippet")
    assert_empty Version.where(kind: "stylesheet", subject_id: @style.id)
  end

  test "an upload over a stylesheet is kept" do
    file = Rack::Test::UploadedFile.new(StringIO.new("body { color: blue }"), "text/css", original_filename: "site.css")
    StylesheetPage.create_or_update_from_upload!(file)
    assert_equal ["part:body"], versions(@style).last.altered
  end
end
