require "yaml"

# Copies the new-reservation email bodies onto both the draft and the
# published snapshot. Load Default Templates leaves published mail alone.
class OmitDonationRequestFromNewReservationEmail < ActiveRecord::Migration[8.1]
  class MigrationReservationEmailTemplate < ActiveRecord::Base
    self.table_name = "reservation_email_templates"
  end

  def up
    template = MigrationReservationEmailTemplate.find_by(name: "new_reservation_email")
    return if template.nil?

    directory = Rails.root.join("db/reservation_email_templates")
    attributes = YAML.safe_load_file(directory.join("templates.yml")).fetch("new_reservation_email")
    body_html = File.read(directory.join(attributes.fetch("html_file")))
    body_text = File.read(directory.join(attributes.fetch("text_file")))

    template.update!(
      body_html: body_html,
      body_text: body_text,
      published_body_html: body_html,
      published_body_text: body_text,
      updated_at: Time.current
    )
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
