# frozen_string_literal: true

RSpec.describe "tasks/release" do
  fab!(:origin_template) do
    directory = Dir.mktmpdir("release-origin-", concurrency_safe_tmp_dir)
    Dir.chdir(directory) do
      FileUtils.mkdir_p "lib"
      FileUtils.mkdir_p "tmp"

      File.write(".gitignore", "tmp\n")
      File.write("lib/version.rb", fake_version_rb("2025.12.0-latest"))
      versions =
        (1..12).each_with_object({}) do |month, hash|
          hash["2025.#{month}"] = { "released" => month <= 6, "esr" => [1, 7].include?(month) }
        end
      File.write("versions.json", JSON.pretty_generate(versions))

      git "init"
      git "config", "commit.gpgsign", "false"
      git "checkout", "-b", "main"
      git "add", "."
      git "commit", "-m", "Initial commit"

      git "checkout", "-b", "stable"
      File.write("lib/version.rb", fake_version_rb("3.1.2"))
      git "add", "."
      git "commit", "-m", "Previous stable version bump"

      git "checkout", "main"
      git "config", "receive.denyCurrentBranch", "ignore"
    end
    directory
  end

  let(:tmpdir) { Dir.mktmpdir }
  let(:origin_path) { "#{tmpdir}/origin-repo" }
  let(:local_path) { "#{tmpdir}/local-repo" }

  before do
    ENV["RUNNING_RELEASE_IN_RSPEC_TESTS"] = "1"
    FileUtils.cp_r(origin_template, origin_path)
    git "clone", "-b", "main", origin_path, local_path
  end

  after do
    FileUtils.remove_entry(tmpdir)
    ENV.delete("RUNNING_RELEASE_IN_RSPEC_TESTS")
  end

  def git(*args)
    out, err, status = Open3.capture3("git", *args)
    raise "Command failed: git #{args.inspect}\n#{out}\n#{err}" unless status.success?
    out
  end

  def fake_version_rb(version)
    File.read("#{Rails.root.join("lib/version.rb")}").sub(
      /STRING = ".*"/,
      "STRING = \"#{version}\"",
    )
  end

  def update_versions_json(overrides)
    Dir.chdir(origin_path) do
      git "checkout", "main"
      current = JSON.parse(File.read("versions.json"))
      File.write("versions.json", JSON.pretty_generate(current.merge(overrides)))
      git "add", "versions.json"
      git "commit", "-m", "Update versions.json"
    end
  end

  describe "release:stage_security_fixes" do
    subject(:run_task) do
      Dir.chdir(local_path) do
        capture_stdout { invoke_rake_task("release:stage_security_fixes", base_branch) }
      end
    end

    let(:base_branch) { "main" }
    let(:origin_main_commits) do
      Dir.chdir(origin_path) { git("log", "--pretty=%s", base_branch).lines.map(&:strip) }
    end
    let(:pr_list_json) do
      [
        {
          "number" => 2,
          "title" => "Security fix two",
          "body" =>
            "https://github.com/discourse/discourse/security/advisories/GHSA-aaaa-bbbb-cccc",
          "headRefName" => "security-fix-two",
        },
        {
          "number" => 1,
          "title" => "Security fix one",
          "body" =>
            "Description for fix one\nhttps://github.com/discourse/discourse/security/advisories/GHSA-1111-2222-3333",
          "headRefName" => "security-fix-one",
        },
      ].to_json
    end

    def origin_file(path)
      Dir.chdir(origin_path) { git("show", "#{base_branch}:#{path}") }
    end

    before do
      allow(ReleaseUtils).to receive(:gh).and_call_original
      allow(ReleaseUtils).to receive(:gh).with(
        "pr",
        "list",
        "--repo",
        "discourse/discourse-private-mirror",
        "--base",
        base_branch,
        "--state",
        "open",
        "--json",
        "number,title,body,headRefName",
        "--limit",
        "100",
        capture: true,
      ).and_return(pr_list_json)

      ENV["SECURITY_FIX_GHSA_IDS"] = "ghsa-1111-2222-3333,GHSA-aaaa-bbbb-cccc"

      Dir.chdir(origin_path) do
        git "checkout", "-b", "security-fix-one"
        File.write("firstfile.txt", "contents")
        git "add", "firstfile.txt"
        git "commit", "-m", "security fix one, commit one"
        File.write("secondfile.txt", "contents")
        git "add", "secondfile.txt"
        git "commit", "-m", "security fix one, commit two"
        git "checkout", "main"
        git "checkout", "-b", "security-fix-two"
        File.write("somefile.txt", "contents")
        git "add", "somefile.txt"
        git "commit", "-m", "security fix two"
      end

      # Add privatemirror as alias for origin so fetch works
      Dir.chdir(local_path) { git "remote", "add", "privatemirror", origin_path }
    end

    after { ENV.delete("SECURITY_FIX_GHSA_IDS") }

    context "when accepting the version bump" do
      before { run_task }

      it "squash-merges security fix PRs in order" do
        expect(origin_main_commits).to eq(
          [
            "DEV: Bump development branch to v2025.12.0-latest.1",
            "Security fix two",
            "Security fix one",
            "Initial commit",
          ],
        )
      end

      it "includes files from all security fixes" do
        expect(origin_file("firstfile.txt")).to eq("contents")
        expect(origin_file("secondfile.txt")).to eq("contents")
        expect(origin_file("somefile.txt")).to eq("contents")
      end

      it "bumps the development version" do
        expect(origin_file("lib/version.rb")).to include('STRING = "2025.12.0-latest.1"')
      end
    end

    context "when declining the version bump" do
      before do
        allow(ReleaseUtils).to receive(:confirm).and_return(false)
        run_task
      end

      it "squash-merges security fix PRs without a version bump" do
        expect(origin_main_commits).to eq(
          ["Security fix two", "Security fix one", "Initial commit"],
        )
      end

      it "does not modify the version" do
        expect(origin_file("lib/version.rb")).to include('STRING = "2025.12.0-latest"')
      end
    end

    context "when targeting a release branch" do
      let(:base_branch) { "release/2025.6" }
      let(:pr_list_json) do
        [
          {
            "number" => 1,
            "title" => "Security fix for release branch",
            "body" =>
              "https://github.com/discourse/discourse/security/advisories/GHSA-release-test-1234",
            "headRefName" => "security-fix-for-release-branch",
          },
        ].to_json
      end

      before do
        ENV["SECURITY_FIX_GHSA_IDS"] = "GHSA-release-test-1234"

        Dir.chdir(origin_path) do
          git "checkout", "-b", base_branch
          File.write("lib/version.rb", fake_version_rb("2025.6.0"))
          git "add", "lib/version.rb"
          git "commit", "-m", "Initial release branch commit"
          git "config", "receive.denyCurrentBranch", "ignore"
          git "checkout", "main"

          git "checkout", "-b", "security-fix-for-release-branch"
          File.write("releasefile.txt", "contents")
          git "add", "releasefile.txt"
          git "commit", "-m", "security fix for release branch"
        end

        Dir.chdir(local_path) { git "fetch", "origin" }
      end

      it "bumps the patch version" do
        run_task
        expect(origin_file("lib/version.rb")).to include('STRING = "2025.6.1"')
      end

      it "squash-merges security fixes and adds version bump commit" do
        run_task
        expect(origin_main_commits.first(3)).to eq(
          [
            "DEV: Bump release branch to v2025.6.1",
            "Security fix for release branch",
            "Initial release branch commit",
          ],
        )
      end
    end
  end

  describe "release:update_security_advisories" do
    subject(:run_task) do
      Dir.chdir(local_path) do
        capture_stdout { invoke_rake_task("release:update_security_advisories") }
      end
    end

    let(:draft_advisories) do
      [
        { "ghsa_id" => "GHSA-1234-5678-9abc", "state" => "draft", "summary" => "Security issue 1" },
        { "ghsa_id" => "GHSA-abcd-efgh-ijkl", "state" => "draft", "summary" => "Security issue 2" },
      ]
    end

    let(:gh_api_response) { JSON.generate([draft_advisories]) }
    let(:updated_advisories) { [] }

    before do
      allow(ReleaseUtils).to receive(:gh) do |*args, **kwargs|
        if args[0..3] ==
             %w[api repos/discourse/discourse/security-advisories?state=draft --paginate --slurp]
          gh_api_response
        elsif args[0] == "api" && args[1].match?(%r{security-advisories/GHSA-}) &&
              args[2] == "--method"
          updated_advisories << JSON.parse(kwargs[:input])
          "{}"
        else
          true
        end
      end

      Dir.chdir(origin_path) do
        git "checkout", "-b", "release/2025.5"
        File.write("lib/version.rb", fake_version_rb("2025.5.2"))
        git "add", "lib/version.rb"
        git "commit", "-m", "version 2025.5.2"

        git "checkout", "-b", "release/2025.6"
        File.write("lib/version.rb", fake_version_rb("2025.6.0"))
        git "add", "lib/version.rb"
        git "commit", "-m", "version 2025.6.0"

        git "checkout", "main"
      end

      update_versions_json(
        {
          "2025.5" => {
            "released" => true,
            "supported" => true,
          },
          "2025.6" => {
            "released" => true,
            "supported" => true,
          },
          "2025.12" => {
            "released" => false,
            "supported" => true,
          },
        },
      )
    end

    context "when choosing intermediate release for latest" do
      before do
        prompt = instance_double(TTY::Prompt)
        allow(TTY::Prompt).to receive(:new).and_return(prompt)
        allow(prompt).to receive(:select).and_return(:intermediate)
      end

      it "updates advisories with correct patched versions" do
        run_task

        expect(updated_advisories.size).to eq(2)

        vulnerabilities = updated_advisories.first["vulnerabilities"]
        expect(vulnerabilities.size).to eq(3)

        expect(vulnerabilities[0]).to include(
          "vulnerable_version_range" => ">= 0",
          "patched_versions" => "2025.5.3",
        )
        expect(vulnerabilities[1]).to include(
          "vulnerable_version_range" => ">= 2025.6.0-latest",
          "patched_versions" => "2025.6.1",
        )
        expect(vulnerabilities[2]).to include(
          "vulnerable_version_range" => ">= 2025.12.0-latest",
          "patched_versions" => "2025.12.0-latest.1",
        )
      end
    end

    context "when choosing monthly release for latest" do
      before do
        prompt = instance_double(TTY::Prompt)
        allow(TTY::Prompt).to receive(:new).and_return(prompt)
        allow(prompt).to receive(:select).and_return(:monthly)
      end

      it "uses the current patch version for latest" do
        run_task

        vulnerabilities = updated_advisories.first["vulnerabilities"]
        expect(vulnerabilities[2]).to include(
          "vulnerable_version_range" => ">= 2025.12.0-latest",
          "patched_versions" => "2025.12.0",
        )
      end
    end

    context "when there are no draft advisories" do
      let(:gh_api_response) { JSON.generate([[]]) }

      it "outputs a message and does nothing" do
        output = run_task
        expect(output).to include("No draft advisories to update")
        expect(updated_advisories).to be_empty
      end
    end

    context "when advisories have DRAFT summary prefix" do
      let(:draft_advisories) do
        [
          {
            "ghsa_id" => "GHSA-1234-5678-9abc",
            "state" => "draft",
            "summary" => "DRAFT - placeholder",
          },
        ]
      end

      it "skips advisories with DRAFT summary prefix" do
        output = run_task
        expect(output).to include("No draft advisories to update")
        expect(updated_advisories).to be_empty
      end
    end
  end
end
