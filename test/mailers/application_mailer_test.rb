require "test_helper"

class ApplicationMailerTest < ActionMailer::TestCase
  setup do
    @original_default_url_options = ActionMailer::Base.default_url_options
    @original_default_params = PasswordsMailer.default_params
  end

  teardown do
    ActionMailer::Base.delivery_method = :test
    ActionMailer::Base.smtp_settings = {}
    ActionMailer::Base.default_url_options = @original_default_url_options
    PasswordsMailer.default_params = @original_default_params
  end

  test "uses configured sender and smtp settings" do
    Setting.instance.update(
      email_from_address: "Troop 100 <troop100@example.com>",
      smtp_address: "smtp.example.com",
      smtp_port: 587,
      smtp_user_name: "smtp-user",
      smtp_password: "smtp-password",
      smtp_authentication: "plain",
      smtp_encryption: "starttls"
    )

    email = PasswordsMailer.reset(users(:admin))

    assert_equal [ "troop100@example.com" ], email.from
    assert_equal :smtp, ActionMailer::Base.delivery_method
    assert_equal "smtp.example.com", ActionMailer::Base.smtp_settings[:address]
    assert_equal 587, ActionMailer::Base.smtp_settings[:port]
    assert_equal "smtp-user", ActionMailer::Base.smtp_settings[:user_name]
  end

  test "uses configured site url for links" do
    Setting.instance.update(site_url: "https://trees.example.org:8443")

    email = PasswordsMailer.reset(users(:admin))

    assert_includes email.body.encoded, "https://trees.example.org:8443"

    options = ActionMailer::Base.default_url_options
    assert_equal "trees.example.org", options[:host]
    assert_equal "https", options[:protocol]
    assert_equal 8443, options[:port]
  end
end

# --- test-domain blocking (production/development only) ---

class BogusDomainTestMailer < ApplicationMailer
  def notify(recipient, cc: nil, bcc: nil)
    mail(to: recipient, cc: cc, bcc: bcc, subject: "Hello", body: "Body")
  end

  def reservation_notice(reservation)
    @reservation = reservation
    mail(to: reservation.email, subject: "Hello", body: "Body")
  end

  def contact_notice(contact)
    @contact = contact
    mail(to: contact.email, subject: "Hello", body: "Body")
  end
end

class ApplicationMailerBogusDomainTest < ActionMailer::TestCase
  setup do
    ActionMailer::Base.deliveries.clear
    @original_delivery_method = ActionMailer::Base.delivery_method
    ActionMailer::Base.delivery_method = :test
  end

  teardown do
    ActionMailer::Base.delivery_method = @original_delivery_method
  end

  test "blocks delivery to every reserved test domain in production and development" do
    [ "production", "development" ].each do |environment|
      Reservation::BOGUS_EMAIL_DOMAINS.each do |domain|
        with_rails_env(environment) do
          ActionMailer::Base.deliveries.clear
          logs_before = Log.count
          email = BogusDomainTestMailer.notify("person@#{domain}").deliver_now

          assert_not email.perform_deliveries, "expected person@#{domain} to be blocked in #{environment}"
          assert_equal [], ActionMailer::Base.deliveries
          assert_equal logs_before + 1, Log.count
        end
      end
    end
  end

  test "test-domain matching is case-insensitive and covers subdomains" do
    with_rails_env("production") do
      email = BogusDomainTestMailer.notify("Person@Sub.EXAMPLE.com").deliver_now

      assert_not email.perform_deliveries
      assert_equal [], ActionMailer::Base.deliveries
    end
  end

  test "blocks when any recipient (to, cc, or bcc) is on a test domain" do
    with_rails_env("production") do
      [ { to: "ok@scouts.org", cc: "x@example.com" },
        { to: "ok@scouts.org", bcc: "x@test" },
        { to: [ "ok@scouts.org", "x@example.net" ] } ].each do |args|
        ActionMailer::Base.deliveries.clear
        recipient = args.delete(:to)
        email = BogusDomainTestMailer.notify(recipient, **args).deliver_now

        assert_not email.perform_deliveries
        assert_equal [], ActionMailer::Base.deliveries
      end
    end
  end

  test "allows delivery to non-test domains in production and development" do
    [ "production", "development" ].each do |environment|
      with_rails_env(environment) do
        ActionMailer::Base.deliveries.clear
        email = BogusDomainTestMailer.notify("person@scouts.org").deliver_now

        assert email.perform_deliveries
        assert_equal 1, ActionMailer::Base.deliveries.size
      end
    end
  end

  test "does not block test-domain recipients outside production and development" do
    with_rails_env("test") do
      email = BogusDomainTestMailer.notify("person@example.com").deliver_now

      assert email.perform_deliveries
      assert_equal 1, ActionMailer::Base.deliveries.size
    end
  end

  test "records an error log associated with the related reservation" do
    reservation = reservations(:address_verification_1)

    with_rails_env("production") do
      assert_difference -> { Log.where(log_type: "error").count }, 1 do
        BogusDomainTestMailer.reservation_notice(reservation).deliver_now
      end
    end

    log = Log.where(log_type: "error").recent_first.first
    assert_equal "error", log.log_type
    assert_equal reservation.id, log.reservation_id
    assert_nil log.contact_id
  end

  test "records an error log associated with the related contact" do
    contact = contacts(:name_and_email)

    with_rails_env("production") do
      assert_difference -> { Log.where(log_type: "error").count }, 1 do
        BogusDomainTestMailer.contact_notice(contact).deliver_now
      end
    end

    log = Log.where(log_type: "error").recent_first.first
    assert_equal "error", log.log_type
    assert_equal contact.id, log.contact_id
  end

  test "records an error log associated with a contact matched by recipient address" do
    contact = Contact.create!(name: "Bogus Contact", email: "bogus@example.com")

    with_rails_env("production") do
      assert_difference -> { Log.where(log_type: "error").count }, 1 do
        BogusDomainTestMailer.notify(contact.email).deliver_now
      end
    end

    log = Log.where(log_type: "error").recent_first.first
    assert_equal contact.id, log.contact_id
  end

  test "blocked sends do not raise" do
    with_rails_env("production") do
      assert_nothing_raised { BogusDomainTestMailer.notify("person@example.com").deliver_now }
    end
  end

  private

  def with_rails_env(environment)
    original = Rails.env
    Rails.env = environment
    yield
  ensure
    Rails.env = original.to_s
  end
end
