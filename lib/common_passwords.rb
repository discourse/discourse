# frozen_string_literal: true

# CommonPasswords will check a given password against a list of the most commonly used passwords.
# The list comes from https://github.com/danielmiessler/SecLists/tree/master/Passwords
# specifically the list of 10 million passwords, top 100k, filtered by length

class CommonPasswords
  PASSWORD_FILE = Rails.root.join("lib/common_passwords/10-char-common-passwords.txt").to_s
  LIST_KEY = "discourse-common-passwords"
  EMPTY_SET = Set.new.freeze
  MISSING_FILE_RETRY_INTERVAL_SECONDS = 60.0
  private_constant :EMPTY_SET, :MISSING_FILE_RETRY_INTERVAL_SECONDS

  @mutex = Mutex.new
  @password_list = nil
  @missing_file_logged_at = nil

  def self.common_password?(password)
    return false if password.blank?
    password_list.include?(password)
  end

  def self.preload!
    password_list
    nil
  end

  def self.reset!
    @mutex.synchronize do
      @password_list = nil
      @missing_file_logged_at = nil
    end
    nil
  end

  def self.password_list
    list = @password_list
    return list if list

    @mutex.synchronize do
      return @password_list if @password_list

      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      if @missing_file_logged_at &&
           (now - @missing_file_logged_at) < MISSING_FILE_RETRY_INTERVAL_SECONDS
        return EMPTY_SET
      end

      loaded = load_passwords
      if loaded
        @missing_file_logged_at = nil
        @password_list = loaded
      else
        @missing_file_logged_at = now
        EMPTY_SET
      end
    end
  end
  private_class_method :password_list

  def self.load_passwords
    File.readlines(PASSWORD_FILE, chomp: true).to_set(&:freeze).freeze
  rescue Errno::ENOENT
    # tolerate this so we don't block signups
    Rails.logger.error "Common passwords file #{PASSWORD_FILE} is not found! Common password checking is skipped."
    nil
  end
  private_class_method :load_passwords
end
