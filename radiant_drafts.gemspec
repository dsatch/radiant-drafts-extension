require_relative "lib/radiant_drafts/version"

Gem::Specification.new do |spec|
  spec.name        = "radiant_drafts"
  spec.version     = RadiantDrafts::VERSION
  spec.authors     = [ "Dean Satchell" ]
  spec.homepage    = "https://github.com/dsatch/radiant-drafts-extension"
  spec.summary     = "Changes to live pages that wait for approval, for Radiant CMS"
  spec.description = "Radiant CMS extension to prepare changes to a page that's already live, compare and preview them, and approve or undo them."
  spec.license     = "MIT"

  spec.required_ruby_version = ">= 3.3"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.add_dependency "radiant"
  spec.add_dependency "diff-lcs", "~> 1.5"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db}/**/*", "lib/**/*", "docs/**/*", "LICENSE", "README.md"]
  end
end
