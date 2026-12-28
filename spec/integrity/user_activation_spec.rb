# frozen_string_literal: true

RSpec.describe "User activation" do
  it "activates users through User#mark_active" do
    allowed_files = %w[
      app/models/user.rb
      db/fixtures/009_users.rb
      lib/discourse_dev/config.rb
      lib/tasks/populate.thor
      plugins/discourse-narrative-bot/db/fixtures/001_discobot.rb
      plugins/discourse-reactions/lib/tasks/reactions.rake
    ]
    offenses =
      Dir[
        "{app,config,db,lib,script}/**/*.{rb,rake,thor}",
        "plugins/*/{app,db,lib}/**/*.{rb,rake,thor}",
        "plugins/*/plugin.rb"
      ].select do |file|
        File.foreach(file).grep(/\.active\s*=\s*true\b/).grep_v(/\b(?:AND|OR|WHERE)\b/).any?
      end

    expect(offenses - allowed_files).to be_empty, <<~TEXT
      Assigning `active = true` keeps a password chosen before anyone proved
      ownership of the email address. Use `user.mark_active` or `user.activate`.

      Offenses:
      #{(offenses - allowed_files).join("\n")}
    TEXT
  end
end
