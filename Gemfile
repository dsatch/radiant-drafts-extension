source "https://rubygems.org"

gemspec name: "radiant_drafts"

# Radiant on Rails 8, from its rails8 branch. Radiant isn't on rubygems.org as a
# Rails 8 gem yet.
gem "radiant", github: "radiant/radiant", branch: "rails8"
gem "sqlite3", ">= 2.1"
gem "trilogy" # to test on MySQL

gem "minitest", "~> 5.25"
gem "rake"

# Limited users' changes are tested with these. They're optional.
gem "radiant_page_reader_group_permissions", github: "dsatch/radiant-page_reader_group_permissions-extension", branch: "rails8"
gem "radiant_reader", github: "dsatch/radiant-reader-extension", branch: "rails8"
gem "radiant_layouts", github: "dsatch/radiant-share-layouts-extension", branch: "rails8"

# Files attached to a page are part of a change to it, and are guarded with
# the site's snippets.
gem "radiant_clipped", github: "dsatch/radiant-clipped-extension", branch: "rails8"
gem "radiant_snippets", github: "dsatch/radiant-snippets-extension", branch: "rails8"

# Their screens are ways round asking, which the tests try.
gem "radiant_find_replace", github: "dsatch/radiant-find_replace-extension", branch: "rails8"
gem "radiant_page_copy", github: "dsatch/radiant-page-copy-extension", branch: "rails8"

# Assistants can suggest changes.
gem "radiant_assistant", github: "dsatch/radiant-assistant-extension", branch: "rails8"

# Stylesheets and scripts can be changed as well.
gem "radiant_sheets", github: "dsatch/radiant-sheets-extension", branch: "rails8"
