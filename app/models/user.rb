class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :articles, dependent: :nullify

  enum :role, { editor: "editor", admin: "admin" }

  def self.ransackable_attributes(auth_object = nil)
  ["created_at", "email", "id", "name", "role", "updated_at",
   "reset_password_token", "reset_password_sent_at", "remember_created_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["articles"]
  end
end