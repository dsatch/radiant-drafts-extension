module RadiantDrafts
  # In each record that changes can be suggested to.
  module Suggestible
    extend ActiveSupport::Concern

    included do
      kinds = self <= ::Page ? %w[page stylesheet javascript] : [Change::KINDS.key(name)]
      has_many :suggested_changes, -> { where(kind: kinds) }, class_name: "RadiantDrafts::Change", foreign_key: :subject_id, dependent: :delete_all
    end
  end
end
