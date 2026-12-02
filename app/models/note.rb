class Note < ApplicationRecord
  belongs_to :user, optional: true

  validates :body, presence: true

  scope :recent_first, -> { order(updated_at: :desc) }
end
