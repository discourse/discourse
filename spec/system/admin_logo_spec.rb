# frozen_string_literal: true

describe "Admin Logo Page" do
  fab!(:admin)

  let(:logo_page) { PageObjects::Pages::AdminLogo.new }
  let(:image_file) { file_from_fixtures("logo.png", "images") }

  before { sign_in(admin) }

  describe "primary section" do
    let(:primary_section_logos) { %i[logo logo_dark large_icon favicon logo_small logo_small_dark] }

    # parity: logo.primary.upload
    # parity: logo.primary.remove
    # parity: logo.favicon.ico
    it "can upload an ICO favicon, upload primary images, and remove them" do
      logo_page.visit
      logo_page.form.upload_image(:favicon, file_from_fixtures("smallest.ico", "images"))
      expect(logo_page.form.image_uploader(:favicon)).to have_uploaded_image

      logo_page.form.submit
      expect(logo_page.form).to have_saved_successfully

      logo_page.visit

      expect(logo_page.form.image_uploader(:favicon)).to have_uploaded_image
      logo_page.form.remove_image(:favicon)

      expect(logo_page.form).to have_no_form_field(:logo_dark)
      logo_page.form.toggle_dark_mode(:logo_dark_required)
      expect(logo_page.form).to have_form_field(:logo_dark)

      expect(logo_page.form).to have_no_form_field(:logo_small_dark)
      logo_page.form.toggle_dark_mode(:logo_small_dark_required)
      expect(logo_page.form).to have_form_field(:logo_small_dark)

      primary_section_logos.each do |image_type|
        logo_page.form.upload_image(image_type, image_file)
      end

      primary_section_logos.each do |image_type|
        expect(logo_page.form.image_uploader(image_type)).to have_uploaded_image
      end

      logo_page.form.submit
      expect(logo_page.form).to have_saved_successfully

      logo_page.visit

      expect(logo_page.form).to have_form_field(:logo_dark)
      expect(logo_page.form).to have_form_field(:logo_small_dark)

      primary_section_logos.each do |image_type|
        expect(logo_page.form.image_uploader(image_type)).to have_uploaded_image
      end

      primary_section_logos.each { |image_type| logo_page.form.remove_image(image_type) }

      logo_page.form.submit

      try_until_success do
        primary_section_logos.each { |image_type| expect(SiteSetting.send(image_type)).to eq(nil) }
      end
    end
  end

  describe "mobile, email, and social media sections" do
    let(:mobile_section_logos) { %i[mobile_logo mobile_logo_dark manifest_icon apple_touch_icon] }
    let(:email_section_logos) { %i[digest_logo] }
    let(:social_media_section_logos) { %i[opengraph_image] }
    let(:secondary_section_logos) do
      mobile_section_logos + email_section_logos + social_media_section_logos
    end

    # parity: logo.mobile.upload
    # parity: logo.mobile.remove
    # parity: logo.email.upload
    # parity: logo.email.remove
    # parity: logo.social.upload
    # parity: logo.social.remove
    it "can upload and remove images across all secondary sections" do
      logo_page.visit
      logo_page.form.expand_mobile_section

      expect(logo_page.form).to have_no_form_field(:mobile_logo_dark)
      logo_page.form.toggle_dark_mode(:mobile_logo_dark_required)
      expect(logo_page.form).to have_form_field(:mobile_logo_dark)

      mobile_section_logos.each { |image_type| logo_page.form.upload_image(image_type, image_file) }

      logo_page.form.expand_email_section
      email_section_logos.each { |image_type| logo_page.form.upload_image(image_type, image_file) }

      logo_page.form.expand_social_media_section
      social_media_section_logos.each do |image_type|
        logo_page.form.upload_image(image_type, image_file)
      end

      secondary_section_logos.each do |image_type|
        expect(logo_page.form.image_uploader(image_type)).to have_uploaded_image
      end

      logo_page.form.submit
      expect(logo_page.form).to have_saved_successfully

      logo_page.visit
      logo_page.form.expand_mobile_section
      logo_page.form.expand_email_section
      logo_page.form.expand_social_media_section

      expect(logo_page.form).to have_form_field(:mobile_logo_dark)

      secondary_section_logos.each do |image_type|
        expect(logo_page.form.image_uploader(image_type)).to have_uploaded_image
      end

      secondary_section_logos.each { |image_type| logo_page.form.remove_image(image_type) }

      logo_page.form.submit
      expect(logo_page.form).to have_saved_successfully

      secondary_section_logos.each { |image_type| expect(SiteSetting.send(image_type)).to eq(nil) }
    end
  end
end
