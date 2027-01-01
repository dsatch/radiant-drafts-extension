require "test_helper"

# With the page permissions extension, somebody limited to their group's pages
# is limited to them for changes too.
class LimitedUsersTest < ActionDispatch::IntegrationTest
  setup do
    @admin, @lee = user("admin", admin: true), user("lee")
    group = RadiantReader::Group.create!(name: "North")
    reader = RadiantReader::Reader.for_user(@lee)
    reader.groups << group
    @home = page("Home", body: "Welcome")
    @north = page("North", parent: @home, body: "Meet here. <r:title />")
    @north.update!(owning_group: group)
    @south = page("South", parent: @home, body: "South")
  end

  test "changes only to pages they can edit" do
    fields = begin
      sign_in @admin
      form("/admin/pages/#{@south.id}/edit").merge("page[title]" => "Mine")
    end
    sign_in @lee
    send_form @south, fields, drafts: "send"
    assert_empty RadiantDrafts::Change.all
    send_form @north, form("/admin/pages/#{@north.id}/edit").merge("page[title]" => "North group"), drafts: "send"
    assert_equal ["title"], newest.merge.changed
  end

  test "a part that only administrators and designers can change isn't in their change" do
    @north.parts.create!(name: "sidebar", content: "Officers", admins_only: true)
    sign_in @lee
    fields = form("/admin/pages/#{@north.id}/edit")
    assert_empty fields.values.grep("Officers")
    send_form @north, fields.merge(part_field(fields, "body") => "Meet there. <r:title />"), drafts: "send"
    assert_equal ["part:body"], newest.merge.changed
    send_form @north, fields.merge("page[parts_attributes][9][id]" => @north.parts.find_by!(name: "sidebar").id, "page[parts_attributes][9][content]" => "Mine"), drafts: "send"
    assert_response :unprocessable_entity
    assert_equal 1, RadiantDrafts::Change.count
  end

  test "no Radius tags in a change" do
    sign_in @lee
    fields = form("/admin/pages/#{@north.id}/edit")
    send_form @north, fields.merge(part_field(fields, "body") => "Meet here. <r:title /> <r:find url=\"/\"><r:content /></r:find>"), drafts: "send"
    assert_response :unprocessable_entity
    assert_empty RadiantDrafts::Change.all
    send_form @north, fields.merge(part_field(fields, "body") => "Meet there. <r:title />"), drafts: "send"
    assert_equal ["part:body"], newest.merge.changed
  end
end
