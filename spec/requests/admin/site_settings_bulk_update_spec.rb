# frozen_string_literal: true

# One Save for a group of settings (bulk update), as a simple form would send it,
# when one setting's validation depends on another in the same request.
RSpec.describe "Admin site settings bulk update" do
  fab!(:admin)

  before { sign_in(admin) }

  def bulk_update(settings)
    put "/admin/site_settings/bulk_update.json",
        params: {
          settings: settings.transform_values { |value| { value: } },
        }
  end

  # parity: settings-save.bulk.all-or-nothing
  it "saves nothing when one setting is refused, and names the refusal" do
    SiteSetting.contact_email = ""
    SiteSetting.email_address_to_report_illegal_content = ""

    bulk_update(max_flags_per_day: 7, allow_all_users_to_flag_illegal_content: true)

    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"].join).to include(
      I18n.t("errors.site_settings.tl0_and_anonymous_flag"),
    )
    expect(SiteSetting.max_flags_per_day).not_to eq(7)
    expect(SiteSetting.allow_all_users_to_flag_illegal_content).to eq(false)
  end

  # parity: settings-save.bulk.illegal-content-with-email
  it "refuses illegal content flagging sent with the report address it needs" do
    SiteSetting.contact_email = ""
    SiteSetting.email_address_to_report_illegal_content = ""

    bulk_update(
      allow_all_users_to_flag_illegal_content: true,
      email_address_to_report_illegal_content: "illegal@example.com",
    )

    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"].join).to include(
      I18n.t("errors.site_settings.tl0_and_anonymous_flag"),
    )
    expect(SiteSetting.allow_all_users_to_flag_illegal_content).to eq(false)
    expect(SiteSetting.email_address_to_report_illegal_content).to eq("")
  end

  # parity: settings-save.bulk.s3-uploads-with-bucket
  it "refuses S3 uploads sent with the bucket they need" do
    SiteSetting.s3_upload_bucket = ""
    SiteSetting.s3_access_key_id = "key"
    SiteSetting.s3_secret_access_key = "secret"

    bulk_update(enable_s3_uploads: true, s3_upload_bucket: "uploads-bucket")

    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"].join).to include(
      I18n.t("errors.site_settings.s3_upload_bucket_is_required"),
    )
    expect(SiteSetting.enable_s3_uploads).to eq(false)
    expect(SiteSetting.s3_upload_bucket).to eq("")
  end

  # parity: settings-save.bulk.secure-uploads-with-s3
  it "refuses secure uploads sent with the S3 uploads they need" do
    SiteSetting.s3_upload_bucket = "uploads-bucket"
    SiteSetting.s3_access_key_id = "key"
    SiteSetting.s3_secret_access_key = "secret"

    bulk_update(secure_uploads: true, enable_s3_uploads: true)

    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"].join).to include(
      I18n.t("errors.site_settings.secure_uploads_requirements"),
    )
    expect(SiteSetting.secure_uploads).to eq(false)
    expect(SiteSetting.enable_s3_uploads).to eq(false)
  end

  # parity: settings-save.bulk.backup-location-with-bucket
  it "refuses S3 backups sent with the backup bucket they need" do
    SiteSetting.s3_backup_bucket = ""
    SiteSetting.s3_access_key_id = "key"
    SiteSetting.s3_secret_access_key = "secret"

    bulk_update(backup_location: "s3", s3_backup_bucket: "backups-bucket")

    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"].join).to include(
      I18n.t(
        "errors.site_settings.s3_backup_requires_s3_settings",
        setting_name: "s3_backup_bucket",
      ),
    )
    expect(SiteSetting.backup_location).to eq("local")
    expect(SiteSetting.s3_backup_bucket).to eq("")
  end

  # parity: settings-save.bulk.dependency-saved-first
  it "accepts S3 backups once the backup bucket is saved" do
    SiteSetting.s3_backup_bucket = "backups-bucket"
    SiteSetting.s3_access_key_id = "key"
    SiteSetting.s3_secret_access_key = "secret"

    bulk_update(backup_location: "s3", maximum_backups: 3)

    expect(response.status).to eq(204)
    expect(SiteSetting.backup_location).to eq("s3")
  end
end
