# Drops reservation columns that nothing collects or reads. Also removes the
# pickup-reminder clause that printed reservation.unit, including on templates
# already stored in the database. Other template text is left as it is.
class RemoveUnusedReservationColumns < ActiveRecord::Migration[8.1]
  class MigrationReservationEmailTemplate < ActiveRecord::Base
    self.table_name = "reservation_email_templates"
  end

  UNIT_IF = /\{%\s*if reservation\.unit != blank\s*%\}.*?\{%\s*endif\s*%\}/m
  UNIT_VARIABLE = /\{\{\s*reservation\.unit(?:\s*\|[^}]*)?\s*\}\}/

  def up
    strip_unit_from_email_templates
    remove_columns :reservations, :stripe_charge_amount, :distance_to_route, :heard_about_source, :unit, :is_door_hanger
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def strip_unit_from_email_templates
    MigrationReservationEmailTemplate.find_each do |template|
      changes = {}

      %w[body_html body_text published_body_html published_body_text].each do |column|
        original = template[column]
        next if original.blank?

        updated = original.gsub(UNIT_IF, "").gsub(UNIT_VARIABLE, "")
        changes[column] = updated if updated != original
      end

      template.update!(changes.merge("updated_at" => Time.current)) if changes.any?
    end
  end
end
