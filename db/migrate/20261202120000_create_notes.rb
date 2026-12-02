class CreateNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :notes do |t|
      t.references :user, null: true, foreign_key: { on_delete: :nullify }
      t.text :body, null: false

      t.timestamps
    end

    add_index :notes, :updated_at
  end
end
