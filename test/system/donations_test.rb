require "application_system_test_case"

class DonationsTest < ApplicationSystemTestCase
  setup do
    Setting.instance.update(is_donations_enabled: true)
  end

  test "new donation page with donations enabled" do
    make_system_reservation
    assert_selector "h1", text: "Support #{Setting.instance.organization_name}"
    assert_text "Donate Online"
    assert_button "Donate Online"

    assert_text "Donate at Pickup"
    assert_button "Donate at Pickup"

    assert_button "Continue without donation"
    assert_selector ".site-choice-grid .site-choice", count: 3
    assert_selector ".site-choice-grid + .site-prose"

    assert_link "Review or change your details"

    assert_selector ".site-flow", count: 1
    assert_selector ".site-flow-step[aria-current='step']", text: "Donate"
    assert_selector ".site-flow-step", text: "Reserve"
    assert_selector ".site-flow-step", text: "Confirmed"

    assert_text "Our tree pickup service is free, but it's also our biggest fundraiser of the year. Every donation goes straight to our organization and helps our members take part in:"
    assert_selector "li", text: "Summer camps and outdoor adventures"
    assert_selector "li", text: "Community service projects"
    assert_text "A donation of $25 or whatever you can give makes a real difference."
  end

  test "new donation page renders custom markdown content" do
    Setting.instance.update(
      donations_new_page_content: "**Bold pitch** for [our site](https://example.com)\n\n- First benefit\n- Second benefit"
    )
    make_system_reservation

    assert_selector "strong", text: "Bold pitch"
    assert_link "our site", href: "https://example.com"
    assert_selector "li", text: "First benefit"
    assert_selector "li", text: "Second benefit"
  end

  test "donation success page shows default content" do
    visit success_path

    assert_selector "h1", text: "Thank you for your donation"
    assert_no_selector ".site-flow"
    assert_text "Thanks to you, our organization can keep adventuring, leading, and giving back to the community. We'll put your donation to good use."
  end

  test "donation success page renders custom markdown content" do
    Setting.instance.update(
      donations_success_page_content: "**Thanks a bunch!**\n\n- First priority\n- Second priority"
    )
    visit reservation_success_path(reservations(:donation_1).public_token)

    assert_selector "strong", text: "Thanks a bunch!"
    assert_selector "li", text: "First priority"
    assert_selector "li", text: "Second priority"
    assert_link "View your reservation"
    assert_selector ".site-flow", count: 1
    assert_selector ".site-flow-chip", count: 3
    assert_no_selector ".site-flow-step[aria-current='step']"
  end

  test "new donation page with donations disabled" do
    Setting.instance.update(is_donations_enabled: false)
    make_system_reservation
    assert_selector "h1", text: "Donations"
    assert_link "Review or change your details"
    assert_text "Support our mission"
    assert_text Setting::DEFAULT_DONATIONS_PAGE_CONTENT
    assert_selector "h2", text: "How to Donate"
    assert_text "leave cash or a check in a ziplock bag with your tree on the day of pickup"
  end

  test "new donation page shows custom donations page content" do
    Setting.instance.update(
      is_donations_enabled: false,
      donations_page_content: "Custom donations intro copy",
      donations_page_how_to_donate: "Custom how to donate copy"
    )
    make_system_reservation
    assert_selector "h2", text: "How to Donate"
    assert_text "Custom donations intro copy"
    assert_text "Custom how to donate copy"
  end

  test "editing details from the donation step returns to the donation choice" do
    make_system_reservation
    assert_selector "h1", text: "Support #{Setting.instance.organization_name}"

    click_link "Review or change your details"
    assert_selector "h1", text: "Edit Reservation"

    # The edit page points incomplete reservations back to the donation step
    click_link "Back to your donation choice"
    assert_selector "h1", text: "Support #{Setting.instance.organization_name}"

    # Save an edit and land back on the donation step, not a confirmation page
    click_link "Review or change your details"
    fill_in "Street", with: "999 New Street"
    click_button "Update Reservation"
    assert_selector "h1", text: "Support #{Setting.instance.organization_name}"
    assert_text "Reservation updated."
    assert_no_selector "h1", text: "Reservation Confirmed"

    complete_donation
    assert_selector "h1", text: "Reservation Confirmed"
  end

  test "donating at pickup" do
    make_system_reservation
    complete_donation
    assert_selector "h1", text: "Reservation Confirmed"
    assert_selector ".site-flow-chip", count: 3
    assert_no_selector ".site-flow-step[aria-current='step']"
  end

  test "cancelling a reservation from the confirmation page" do
    make_system_reservation
    complete_donation
    assert_text "Reservation Confirmed"

    click_link_or_button "Cancel Reservation"
    accept_confirm
    assert_text "Your tree pickup has been cancelled."
  end

  test "continue without donation" do
    make_system_reservation
    complete_donation("Continue without donation")
    assert_selector "h1", text: "Reservation Confirmed"
  end

  test "confirming with donations disabled" do
    Setting.instance.update(is_donations_enabled: false)
    email = Faker::Internet.email
    make_system_reservation(email)
    click_button "Confirm Your Tree Pickup Reservation"
    assert_selector "h1", text: "Reservation Confirmed"

    reservation = Reservation.find_by(email: email)
    assert_equal "routing", reservation.reload.status
    assert_equal "no_donation", reservation.donation_type
  end
end
