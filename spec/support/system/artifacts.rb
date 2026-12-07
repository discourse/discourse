# frozen_string_literal: true

module SystemArtifacts
  def self.start(page, example)
    page.driver.start_trace if example.metadata[:trace]
    page.driver.start_video if example.metadata[:video]
  end

  def self.stop(page, example)
    if example.metadata[:trace]
      path = artifact_path(example, "trace.json")
      page.driver.stop_trace(path)
      puts "Trace saved at #{path}" unless ENV["CI"]
    end
  ensure
    if example.metadata[:video]
      path = artifact_path(example, "screenrecord.webm")
      page.driver.stop_video(path)
      puts "Recording saved at #{path}" unless ENV["CI"]
    end
  end

  def self.artifact_path(example, suffix)
    FileUtils.mkdir_p(Capybara.save_path)
    File.join(Capybara.save_path, "#{example.metadata[:full_description].parameterize}-#{suffix}")
  end
  private_class_method :artifact_path
end
