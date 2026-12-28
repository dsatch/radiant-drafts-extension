module RadiantDrafts
  module SuggestiblePage
    extend ActiveSupport::Concern

    included do
      has_many :suggested_changes, class_name: "RadiantDrafts::Change", foreign_key: :page_id, inverse_of: :page, dependent: :delete_all
    end
  end
end
