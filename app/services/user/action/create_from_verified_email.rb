# frozen_string_literal: true

class User::Action::CreateFromVerifiedEmail < Service::ActionBase
  option :email
  option :username
  option :generated_username, default: -> { false }
  option :ip_address, optional: true
  option :user_fields, optional: true
  option :name, optional: true
  option :password, optional: true

  def call
    raise Discourse::SiteArchived if SiteSetting.site_archived

    user = User.where(staged: true).with_email(email).first
    if user
      user.with_lock do
        if !user.staged? || !user.user_emails.where(email: email).exists?
          user.errors.add(:base, I18n.t("login.something_already_taken"))
          raise ActiveRecord::RecordInvalid.new(user)
        end

        create_user(user)
      end
    else
      create_user(User.new)
    end
  end

  private

  def create_user(user)
    user.active = false
    user.unstage!

    user.attributes = {
      email: email,
      username: username,
      name: name.presence || user.name,
      active: false,
      locale: I18n.locale,
      ip_address: ip_address,
      registration_ip_address: ip_address,
    }

    assign_user_fields(user)
    user.password = password if password.present?

    user.enforce_username_restrictions = username.present?

    if SiteSetting.must_approve_users? && EmailValidator.can_auto_approve_user?(email)
      ReviewableUser.set_approved_fields!(user, Discourse.system_user)
    end

    user.tap(&:save)
  end

  def assign_user_fields(user)
    return if user_fields.blank?

    fields = user.custom_fields
    UserField
      .where(show_on_signup: true)
      .includes(:user_field_options)
      .each do |field|
        value = UserCreator.clean_custom_field_values(field, user_fields[field.id.to_s])
        value = nil if value == "false"
        fields["#{User::USER_FIELD_PREFIX}#{field.id}"] = value[
          0...UserField.max_length
        ] if value.present?
      end
    user.custom_fields = fields
  end
end
