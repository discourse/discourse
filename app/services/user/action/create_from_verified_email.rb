# frozen_string_literal: true

class User::Action::CreateFromVerifiedEmail < Service::ActionBase
  option :email
  option :ip_address, optional: true
  option :user_fields, optional: true
  option :name, optional: true

  def call
    username = UserNameSuggester.suggest(email)

    user = User.where(staged: true).with_email(email).first
    if user
      user.with_lock do
        if !user.staged? || !user.user_emails.where(email: email).exists?
          user.errors.add(:base, I18n.t("login.something_already_taken"))
          raise ActiveRecord::RecordInvalid.new(user)
        end

        create_user(user, username)
      end
    else
      create_user(User.new, username)
    end
  end

  private

<<<<<<< refs/backport/target
  def create_user(user, username)
    user.unstage! if user.staged?
=======
  def create_user(user)
    user.active = false
    user.unstage!
>>>>>>> refs/backport/source

    user.attributes = {
      email: email,
      username: username,
      name: name.presence || username,
      active: false,
      locale: I18n.locale,
      ip_address: ip_address,
      registration_ip_address: ip_address,
    }

    assign_user_fields(user)

    if SiteSetting.must_approve_users? && EmailValidator.can_auto_approve_user?(email)
      ReviewableUser.set_approved_fields!(user, Discourse.system_user)
    end

    user.save!
    user
  end

  def assign_user_fields(user)
    return if user_fields.blank?

    fields = user.custom_fields
    UserField
      .where(show_on_signup: true)
      .each do |field|
        value = UserCreator.clean_custom_field_values(field, user_fields[field.id.to_s])
        value = nil if value == "false"
        if value.present?
          fields["#{User::USER_FIELD_PREFIX}#{field.id}"] = value[0...UserField.max_length]
        end
      end
    user.custom_fields = fields
  end
end
