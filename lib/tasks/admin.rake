# frozen_string_literal: true

desc "invite an admin to this discourse instance"
task "admin:invite", [:email] => [:environment] do |_, args|
  email = args[:email]
  if !email || email !~ /@/
    puts "ERROR: Expecting rake admin:invite[some@email.com]"
    exit 1
  end

  unless user = User.find_by_email(email)
    puts "Creating new account!"
    user = User.new(email: email)
    user.password = SecureRandom.hex
    user.username = UserNameSuggester.suggest(user.email)
  end

  user.active = true
  user.save!

  puts "Granting admin!"
  user.grant_admin!
  user.change_trust_level!(1) if user.trust_level < 1

  user.email_tokens.update_all confirmed: true

  puts "Sending email!"
  email_token =
    user.email_tokens.create!(email: user.email, scope: EmailToken.scopes[:password_reset])
  Jobs.enqueue(
    :user_email,
    type: "account_created",
    user_id: user.id,
    email_token: email_token.token,
  )
end

def grant_admin_privileges(user)
  user.grant_admin!
  user.change_trust_level!(1) if user.trust_level < 1
  user.email_tokens.update_all confirmed: true
  user.activate
end

def create_admin_from_env
  if !Rails.env.development?
    puts "ERROR: ADMIN_EMAIL is only supported in development"
    exit 1
  end

  email = ENV["ADMIN_EMAIL"]
  user = User.find_by_email(email) || User.new(email: email)
  existing_user = user.persisted?

  if ENV["ADMIN_USERNAME"].present?
    user.username = ENV["ADMIN_USERNAME"]
  elsif !existing_user
    user.username = UserNameSuggester.suggest(email)
  end

  if ENV["ADMIN_PASSWORD"].present?
    user.password = ENV["ADMIN_PASSWORD"]
  elsif !existing_user
    user.password = SecureRandom.hex
  end

  user.name = ENV["ADMIN_NAME"] if ENV["ADMIN_NAME"].present?
  if SiteSetting.full_name_requirement == "required_at_signup" && user.name.blank?
    user.name = user.username
  end

  user.active = true
  if !user.save
    puts "ERROR: #{user.errors.full_messages.join(", ")}"
    exit 1
  end

  grant_admin_privileges(user)

  puts "Admin account #{existing_user ? "updated" : "created"} with username #{user.username}"
end

desc <<~DESC
  Creates a forum administrator

  In development, set ADMIN_EMAIL (and optionally ADMIN_USERNAME,
  ADMIN_PASSWORD, ADMIN_NAME) to skip the prompts.
DESC
task "admin:create" => :environment do
  next create_admin_from_env if ENV["ADMIN_EMAIL"].present?

  require "highline/import"

  begin
    email = ask("Email:  ")
    existing_user = User.find_by_email(email)
    had_password = existing_user&.has_password?

    # check if user account already exists
    if existing_user
      # user already exists, ask for password reset
      admin = existing_user
      reset_password =
        ask(
          "User with this email already exists! Do you want to reset the password for this email? (Y/n)  ",
        )
      if reset_password == "" || reset_password.downcase == "y"
        begin
          password = ask("Password:  ") { |q| q.echo = false }
          password_confirmation = ask("Repeat password:  ") { |q| q.echo = false }
          passwords_match = password == password_confirmation

          say("Passwords don't match, try again...") unless passwords_match
        end while !passwords_match
        admin.password = password
      end
    else
      # create new user
      admin = User.new
      admin.email = email
      admin.username = UserNameSuggester.suggest(admin.email)
      begin
        if ENV["RANDOM_PASSWORD"] == "1"
          password = password_confirmation = SecureRandom.hex
        else
          password = ask("Password:  ") { |q| q.echo = false }
          password_confirmation = ask("Repeat password:  ") { |q| q.echo = false }
        end

        passwords_match = password == password_confirmation

        say("Passwords don't match, try again...") unless passwords_match
      end while !passwords_match
      admin.password = password
    end

    admin.name = ask("Full name:  ") if SiteSetting.full_name_requirement == "required_at_signup" &&
      admin.name.blank?

    # save/update user account
    admin.active = true
    saved = admin.save
    say(admin.errors.full_messages.join("\n")) unless saved
  end while !saved

  if existing_user
    say("\nAccount updated successfully!")
    if had_password && !admin.has_password?
      say(
        "The existing password was removed because nobody had verified this email address. Set a new one with a password reset.",
      )
    end
  else
    say("\nAccount created successfully with username #{admin.username}")
  end

  # grant admin privileges
  grant_admin = ask("Do you want to grant Admin privileges to this account? (Y/n)  ")
  if grant_admin == "" || grant_admin.downcase == "y"
    grant_admin_privileges(admin)

    say("\nYour account now has Admin privileges!")
  end
end
