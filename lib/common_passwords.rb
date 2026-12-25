# frozen_string_literal: true

# CommonPasswords will check a given password against a list of the most commonly used passwords.
# The list comes from https://github.com/danielmiessler/SecLists/tree/master/Passwords
# specifically the list of 10 million passwords, top 100k, filtered by length

class CommonPasswords
  PASSWORD_FILE = Rails.root.join("lib/common_passwords/10-char-common-passwords.txt").to_s
  LIST_KEY = "discourse-common-passwords"

  @mutex = Mutex.new

  def self.common_password?(password)
    return false if password.blank?
    passwords.include?(password)
  end

  def self.passwords
    @passwords || @mutex.synchronize { @passwords ||= load_passwords } || Set.new
  end
  private_class_method :passwords

  def self.load_passwords
    File.readlines(PASSWORD_FILE, chomp: true).to_set.freeze
  rescue Errno::ENOENT
    # tolerate this so we don't block signups
    Rails.logger.error "Common passwords file #{PASSWORD_FILE} is not found! Common password checking is skipped."
    nil
  end
  private_class_method :load_passwords
end
