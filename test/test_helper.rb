# Boots Radiant, from the radiant gem, with this extension, the reader and page
# permissions loaded, on an empty database in a temporary folder, or on the empty
# one that TEST_DATABASE_URL names.
require "tmpdir"
require "fileutils"
ENV["RAILS_ENV"] = "test"
database_dir = Dir.mktmpdir("radiant_drafts_test")
at_exit { FileUtils.remove_entry(database_dir) }
ENV["DATABASE_URL"] = ENV["TEST_DATABASE_URL"] || "sqlite3:#{database_dir}/test.sqlite3"

radiant = Gem.loaded_specs.fetch("radiant").full_gem_path
require File.join(radiant, "config/environment")

ActiveRecord.maintain_test_schema = false
ActiveRecord::Schema.verbose = false
ActiveRecord::Migration.verbose = false
load File.join(radiant, "db/schema.rb")
# Loading the schema records the extensions' migrations as run too, once
# Radiant's schema is newer than them; take theirs back off, so they run.
schema_migrations = ActiveRecord::SchemaMigration.new(ActiveRecord::Base.connection_pool)
[RadiantReader, RadiantPageReaderGroupPermissions, RadiantClipped, RadiantSnippets, RadiantAssistant, RadiantDrafts].each do |extension|
  migrations = ActiveRecord::MigrationContext.new(extension::Engine.root.join("db/migrate").to_s)
  migrations.migrations.each { schema_migrations.delete_version(_1.version.to_s) }
  migrations.migrate
end
[Page, User].each(&:reset_column_information)
ActiveStorage::Blob.services = ActiveStorage::Service::Registry.new({ test: { service: "Disk", root: "#{database_dir}/storage" } })
ActiveStorage::Blob.service = ActiveStorage::Blob.services.fetch(:test)
ActionMailer::Base.delivery_method = :test

require "rails/test_help"
require "minitest/mock"

# Radiant keeps its settings in the cache, and a file in its own tmp folder
# to say when they change. Test runs at the same time would share both, and
# read each other's settings.
Rails.cache = ActiveSupport::Cache::MemoryStore.new
Radiant::Config.define_singleton_method(:cache_path) { database_dir }
ActiveSupport::TestCase.setup do
  Radiant::Config.initialize_cache
  UserActionObserver.current_user = nil # whoever the last test signed in
end

module DraftsTests
  PASSWORD = "Rimu-2026".freeze # made up, for these tests

  def user(login, **roles)
    User.create!(name: login.capitalize, login: login, email: "#{login}@example.nz", password: PASSWORD, password_confirmation: PASSWORD, **roles)
  end

  def page(title, parent: nil, slug: title.parameterize, status: 100, published_at: 1.day.ago, fields: {}, **parts)
    record = Page.new(title: title, slug: parent ? slug : "/", breadcrumb: title, parent_id: parent&.id, status_id: status, published_at: published_at)
    parts.each { |name, content| record.parts.build(name: name.to_s, content: content) }
    fields.each { |name, content| record.fields.build(name: name.to_s, content: content) }
    record.save!
    record
  end

  def asset(title)
    file = ActionDispatch::Http::UploadedFile.new(tempfile: Tempfile.new.tap { _1.write("words") && _1.rewind }, filename: "#{title.parameterize}.txt", type: "text/plain")
    RadiantClipped::Asset.create!(upload: file, title: title)
  end

  # Who has to ask.
  def asking(who) = Radiant::Config[RadiantDrafts::WHO_ASKS] = who

  def snapshot(page) = RadiantDrafts::Snapshot.of(page.class.find(page.id))

  # A change as the form would make it, with the page's items altered.
  def change(page, by:, state: "waiting", **items)
    base = snapshot(page)
    wanted = base.merge(items.to_h { |key, value| page.class.column_names.include?(key.to_s) ? [key.to_s, value] : ["part:#{key}", value && { "name" => key.to_s, "filter_id" => nil, "content" => value }] }).compact
    RadiantDrafts::Change.create!(subject: page.class.find(page.id), author: by, author_name: by.name, base: base, wanted: wanted, state: state, sent_at: (Time.current if state == "waiting"))
  end

  def delete_page(page) = Page.find(page.id).destroy!

  def body(page, part = "body") = Page.find(page.id).parts.find_by(name: part)&.content
end
ActiveSupport::TestCase.include DraftsTests
require "active_support/testing/constant_stubbing"
ActiveSupport::TestCase.include ActiveSupport::Testing::ConstantStubbing

class ActionDispatch::IntegrationTest
  def sign_in(user)
    reset!
    post "/admin/login", params: { username_or_email: user.login, password: DraftsTests::PASSWORD }
    assert_response :redirect, "signed in to the admin"
  end

  # The page form as a browser would send it back, from what's on the screen.
  def form(address)
    get address
    assert_response :success
    fields_in(css_select("form:has(#drafts_buttons)").first || css_select("form#edit_page").first)
  end

  def fields_in(form)
    form.css("input, select, textarea").filter_map do |field|
      name = field["name"]
      next if name.blank? || field["type"] == "submit" || (%w[checkbox radio].include?(field["type"]) && !field["checked"])

      value = case field.name
              when "select" then (field.at_css("option[selected]") || field.at_css("option"))&.[]("value")
              when "textarea" then field.text.delete_prefix("\n").gsub("\n", "\r\n")
              else field["value"]
              end
      [name, value.to_s]
    end.to_h
  end

  def part_field(fields, part, what = "content")
    number = fields.find { |name, value| name =~ /\Apage\[parts_attributes\]\[\d+\]\[name\]\z/ && value == part }.first[/\d+/]
    "page[parts_attributes][#{number}][#{what}]"
  end

  def send_form(page, fields, **extra) = patch("/admin/pages/#{page.id}", params: fields.except("_method").merge(extra.stringify_keys))
  def newest = RadiantDrafts::Change.order(:id).last
  def seen = css_select("#decide input[name=seen]").first["value"]

  def approve(change, **extra)
    get "/admin/changes/#{change.id}"
    put "/admin/changes/#{change.id}/approve", params: { seen: seen }.merge(extra)
  end
end
