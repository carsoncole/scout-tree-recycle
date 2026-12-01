class AddContactIdToLogs < ActiveRecord::Migration[8.1]
  def change
    add_reference :logs, :contact, type: :uuid, null: true, index: true
    add_foreign_key :logs, :contacts, column: :contact_id, on_delete: :nullify
  end
end
