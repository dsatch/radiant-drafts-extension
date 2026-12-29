require "test_helper"

# Ways that somebody might try to get something past whoever approves it.
class SecurityTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @dana = user("admin", admin: true), user("dana", designer: true)
    @home = page("Home", body: "Welcome")
    @walk = page("Walk", parent: @home, body: "We meet on Sunday.")
  end

  def look(text, from: "Hi")
    now, wanted = [from, text].map { { "part:body" => { "name" => "body", "filter_id" => nil, "content" => _1 } } }
    RadiantDrafts::CloserLook.new(RadiantDrafts::Merge.new(base: now, live: now, wanted: wanted)).findings.to_h { |kind, what| [kind, what || true] }
  end

  test "scripts are found however they're written" do
    ['<script>x</script>', '<SCRIPT src=x>', '<img src=x onerror=x>', '<svg/onload=x>', '<img src="x"onerror=x>', %(<img src='x'onerror = x>), "<img\nonerror=x>",
     '<img title=">" onerror=x>', "<img o'x onerror=x>", '<a href="javascript:x">', '<a href="java&#115;cript:x">', '<a href="java&#x73;cript:x">', '<a href="java&#115cript:x">', '<a href="javascript&colon;x">',
     %(<a href="java\nscript:x">), '<a href="java&Tab;script:x">', '<a href="java&#10;script:x">', '<iframe src="data:text/html,x">', "[x](javascript:x)"].each { |text| assert look(text)[:scripts], text }
    ["We go on = fine", "a < b and on=1", "<p>once = twice</p>", '<img src="data:image/png;base64,xx">', "<b title=\"on\">x</b>", "&#0;&#55296;&#x110000;&#99999999;"].each { |text| refute look(text)[:scripts], text }
    old = "<script>x</script>"
    refute look("#{old} more", from: old)[:scripts], "it was there already"
    assert look("<script>y</script>", from: old)[:scripts], "it's been altered"
  end

  test "links to other sites say where they really go" do
    { '<a href="https://evil.example/x">' => "evil.example", '<a href="//evil.example">' => "evil.example", '<a href="https://good.example@evil.example/">' => "evil.example",
      '<a href="https://evil.example:8080/">' => "evil.example", '<a href="https:\\\\evil.example">' => "evil.example", '<a href="/\\evil.example">' => "evil.example",
      '<a href="https:/evil.example">' => "evil.example", '<a href="https:evil.example">' => "evil.example", '<a href="https://1.2.3.4/">' => "1.2.3.4", '<a href="https://intranet/">' => "intranet",
      '<a href="https://еvil.рф/">' => "еvil.рф", '<a href="http&#58;//evil.example">' => "evil.example", '<a href="https://evil&#46;example">' => "evil.example",
      %(<a href="https://ev\nil.example">) => "evil.example", "See https://evil.example." => "evil.example", "url(//evil.example/x)" => "evil.example" }.each { |text, host| assert_equal host, look(text)[:links], text }
    ['<a href="/about//us">', "// a note", "//note", "5 // 6", "https: is safer"].each { |text| assert_nil look(text)[:links], text }
  end

  test "characters that don't show are found when they're written as codes too" do
    ["a\u200Bb", "a&#8203;b", "a&#x202E;b"].each { |text| assert look(text)[:hidden], text }
    refute look("Kākā — “fine” 👩‍🌾")[:hidden]
  end

  test "a huge change can still be opened, and shows everything" do
    between = RadiantDrafts::Differences.method(:between)
    { "empty lines" => ["\n" * 20_000, "x\n#{"\n" * 20_000}y"], "two lines over and over" => ["a\nb\n" * 6000, "b\na\nc\n" * 5000],
      "a word over and over" => [(1..40).map { "#{'a ' * 1400}\nsame #{_1}\n" }.join, (1..40).map { "#{'a b ' * 700}\nsame #{_1}\n" }.join], "many tags" => ["", (1..20_000).map { "<r:t#{_1} />" }.join] }.each do |what, (old, new)|
      began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      runs = between.(old, new)
      look(new, from: old)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - began, :<, 3, what
      shows runs, new, :added, what
      shows runs, old, :gone, what
    end
    stub_const(RadiantDrafts::Differences, :MOST_PAIRS, 10) do
      runs = between.("a\n#{"b\n" * 1001}z", "a\n#{"b\n" * 1002}z")
      assert_equal [[:added, "b\n"]], runs.select { |kind, _| %i[gone added].include?(kind) }
    end
  end

  test "somebody who has to ask can't change who can open a file on a live page" do
    asking "everybody"
    RadiantClipped::Asset.include(Module.new { def limit(*) = :limited }) # as the downloads extension does
    file, mine = [@admin, @dana].map { |owner| asset("File").tap { _1.update_columns(created_by_id: owner.id) } }
    RadiantDrafts::Current.set(asker: @dana) do
      assert_raises(RadiantDrafts::Guard::Refused) { file.limit("anyone", []) }
      assert_equal :limited, mine.limit("anyone", [])
      @walk.page_attachments.klass.insert_all([{ page_id: @walk.id, asset_id: mine.id, position: 1 }])
      assert_raises(RadiantDrafts::Guard::Refused) { mine.reload.limit("anyone", []) }
    end
    assert_equal :limited, file.limit("anyone", [])
  end

  test "a change doesn't go live once whoever approved it can't approve" do
    tia = user("tia", designer: true, approves_changes: true)
    { "the tick is taken off" => -> { tia.update!(approves_changes: false) }, "their login is removed" => -> { tia.update!(approves_changes: true); tia.delete } }.each do |what, happens|
      tia.update!(approves_changes: true)
      waiting = change(@walk, by: @dana, body: "Later: #{what}")
      sign_in tia
      approve waiting, go_live_at: 1.hour.from_now.in_time_zone(RadiantDrafts.zone).strftime("%Y-%m-%dT%H:%M")
      assert_equal "scheduled", waiting.reload.state
      happens.call
      travel 2.hours
      get "/walk"
      assert_response :success
      assert_equal "We meet on Sunday.", body(@walk), what
      assert_match(/can't approve changes any more/, waiting.reload.held)
      assert waiting.waiting?
      waiting.destroy
    end
  end

  test "a withdrawn suggestion's name fits where it's kept" do
    made = change(@walk, by: @dana, title: "x")
    made.update!(author_name: "D" * 200, assistant_id: 1)
    made.withdraw
    assert_operator made.reload.decided_by_name.size, :<=, RadiantDrafts::Change.columns_hash["decided_by_name"].limit
  end

  private

  # Nothing's left out of what's shown but lines that are said to be the same.
  def shows(runs, text, kind, what)
    at = 0
    runs.each do |run, words|
      if run == :skipped then words.times { at = text.index("\n", at) + 1 }
      elsif [:same, kind].include?(run)
        assert text[at, words.size] == words, "#{what}: #{kind} at #{at}"
        at += words.size
      end
    end
    assert_equal text.size, at, what
  end
end
