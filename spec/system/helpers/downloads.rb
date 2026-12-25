# frozen_string_literal: true

class Downloads
  def self.folder
    Rails.root.join("tmp/downloads#{ENV["TEST_ENV_NUMBER"]}")
  end

  def self.clear
    FileUtils.rm_rf(folder)
  end
end
