# frozen_string_literal: true

require "tmpdir"

require_relative "../support/live_fake_media"
require_relative "../support/live_file_transfer_helpers"

# Uses two independent Chromium sessions and native RTCPeerConnection/DataChannel.
# Only microphone/camera acquisition is faked.
# Core blocks DNS by default; allow only local mDNS ICE host candidates so the
# two browser processes can connect without relying on external STUN/TURN.
describe "Live mesh file transfers", allow_network: ["*.local"] do
  include LiveFileTransferHelpers

  fab!(:alice) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:bob) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:sender_group) { Fabricate(:group).tap { |group| group.add(alice) } }
  fab!(:room) { Fabricate(:live_room, name: "File transfer room", creator: alice, public: true) }

  let(:menu) { ".fk-d-menu[data-identifier='live-participant-menu']" }
  let(:send_button) { ".live-participant-sidebar-context-menu__send-file-btn" }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_mesh_privacy_warning_enabled = false
    SiteSetting.live_stun_servers = ""
    SiteSetting.authorized_extensions = "*"
    SiteSetting.live_file_transfer_allowed_groups = sender_group.id.to_s
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
  end

  it "cleans up a pending transfer when the peer leaves" do
    join_both
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
    id = using_session(:alice) { send_file("disconnect.dat", [1, 2, 3]) }
    using_session(:bob) do
      expect_status(id, "pending")
      toggle = find(".live-file-transfers__toggle")
      expect(toggle["aria-expanded"]).to eq("true")
      expect(toggle["aria-controls"]).to eq("live-file-transfers-list")
      toggle.click
      expect(toggle["aria-expanded"]).to eq("false")
      expect(page).to have_no_css("#live-file-transfers-list [data-transfer-id='#{id}']")
      toggle.click
      expect(toggle["aria-expanded"]).to eq("true")
      expect(page).to have_css("#live-file-transfers-list [data-transfer-id='#{id}']")
      expect_no_opfs_files(existing_paths)
      click_button(I18n.t("js.live.room.leave"))
      expect_no_opfs_files(existing_paths)
      wait_for_browser(
        "!#{transfers}.some(t => ['pending', 'waiting', 'transferring'].includes(t.status))",
      )
    end
    using_session(:alice) do
      wait_for_browser(
        "!Discourse.lookup('service:live-webrtc').canSendFile(#{room.id}, #{bob.id})",
      )
      wait_for_browser(
        "!#{transfers}.some(t => t.id === #{id.to_json} && ['pending', 'waiting', 'transferring'].includes(t.status))",
      )
      expect(page.evaluate_script("window.__fileChannelEvidence.binarySent")).to eq(0)
    end
  end

  it "uses the configured file size limit in the picker and rejects oversized native channel offers" do
    SiteSetting.live_file_transfer_max_size_mb = 1
    join_both
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }

    using_session(:alice) do
      find(".live-video-tile[data-user-id='#{bob.id}']").right_click
      within(menu) { find(send_button).click }
      expect(page).to have_css(".live-send-file-modal", text: "1 MiB")
      Dir.mktmpdir("live-file-size-limit") do |directory|
        path = File.join(directory, "too-large.bin")
        File.binwrite(path, "x" * (1024 * 1024 + 1))
        find(".live-send-file-modal input[type='file']").attach_file(path)
        expect(page).to have_css(".live-send-file-modal [role='alert']", text: "1 MiB")
      end
      expect(page.evaluate_script("#{transfers}.length")).to eq(0)
      expect(page.evaluate_script("window.__fileChannelEvidence.binarySent")).to eq(0)
      find(".live-send-file-modal .modal-close").click
      # A modified sender must not be able to bypass the receiver's limit.
      page.execute_script(<<~JS)
        window.__fileChannels.find(c => c.readyState === "open").send(JSON.stringify({
          type: "offer", id: crypto.randomUUID(), name: "too-large.bin", size: 1024 * 1024 + 1, chunkSize: 65500
        }));
      JS
    end
    using_session(:bob) do
      wait_for_browser("window.__fileChannelEvidence.offersReceived === 1")
      expect(page.evaluate_script("#{transfers}.length")).to eq(0)
      expect_no_opfs_files(existing_paths)
      expect(page.evaluate_script("window.__fileChannelEvidence.binaryReceived")).to eq(0)
    end

    boundary_id = using_session(:alice) { page.evaluate_script(<<~JS) }
        (() => {
          const id = crypto.randomUUID();
          window.__fileChannels.find(c => c.readyState === "open").send(JSON.stringify({
            type: "offer", id, name: "at-limit.bin", size: 1024 * 1024, chunkSize: 65500
          }));
          return id;
        })()
      JS
    using_session(:bob) do
      expect_status(boundary_id, "pending")
      expect_no_opfs_files(existing_paths)
      transfer_action("rejectFileTransfer", boundary_id)
    end
  end

  it "does not accept incoming offers when no groups are allowed to send" do
    SiteSetting.live_file_transfer_allowed_groups = ""
    join_both(sender_allowed: false)
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
    using_session(:alice) do
      wait_for_browser("window.__fileChannels.some(c => c.readyState === 'open')")
      # Exercise the remote authorization boundary even if a client bypasses its
      # hidden menu. This is still an offer over the native RTC data channel.
      page.execute_script(<<~JS)
        window.__fileChannels.find(c => c.readyState === "open").send(JSON.stringify({
          type: "offer", id: crypto.randomUUID(), name: "unauthorized.dat", size: 3, chunkSize: 65500
        }));
      JS
    end
    using_session(:bob) do
      # Observation happens on the real ordered channel; wait for delivery, not
      # an arbitrary sleep or the absence of an offer that has not arrived yet.
      wait_for_browser("window.__fileChannelEvidence.offersReceived === 1")
      expect(page.evaluate_script("#{transfers}.length")).to eq(0)
      expect(page).to have_no_css(".live-file-transfer__accept")
      expect_no_opfs_files(existing_paths)
      expect(page.evaluate_script("window.__fileChannelEvidence.binaryReceived")).to eq(0)
    end
  end

  def abort_accepted_transfer(action)
    previous_received_bytes =
      using_session(:bob) { page.evaluate_script("window.__fileChannelEvidence.binaryReceived") }
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
    # Large enough to remain in progress while native handles are inspected and
    # the first frame triggers the UI action. No large WebDriver JSON arguments.
    id =
      using_session(:alice) do
        send_file("#{action}-partial.dat", [0, 255, 128, 42] * (4 * 1024 * 1024))
      end
    using_session(:bob) do
      expect_status(id, "pending")
      expect(opfs_files.map { |file| file.fetch("path") } - existing_paths).to eq([])
      page.execute_script(
        "window.__fileAbortOnBinary = #{(action == "leave" ? "leave" : id).to_json}",
      )
      transfer_action("acceptFileTransfer", id)
      wait_for_browser("window.__fileChannelEvidence.binaryReceived > #{previous_received_bytes}")
      if action == "cancel"
        expect_status(id, "cancelled")
      else
        expect(page).to have_no_css(".live-room-page__leave")
        wait_for_browser("!#{transfers}.some(t => t.id === #{id.to_json})")
      end
      expect(page.evaluate_script("window.__fileBackingError")).to be_nil
      # Chromium can expose an additional swap file while createWritable is
      # open. Capture every new path, then require cleanup of the entire unique
      # namespace, including swap files, without counting unrelated exports.
      allocated_paths = page.evaluate_script("window.__fileBackingAtAbort") - existing_paths
      namespaces = allocated_paths.map { |path| path.split("/").first }.uniq
      expect(namespaces.length).to eq(1)
      expect(namespaces.first).to match(/\A\d{13}-[0-9a-f-]{36}\z/)
      expect(allocated_paths).to include(a_string_matching(%r{/[0-9a-f-]{36}\z}))
      try_until_success(timeout: 15) do
        remaining_paths = opfs_files.map { |file| file.fetch("path") }
        expect(remaining_paths.select { |path| namespaces.include?(path.split("/").first) }).to eq(
          [],
        )
      end
    end
    using_session(:alice) do
      wait_for_browser(
        "#{transfers}.some(t => t.id === #{id.to_json} && ['cancelled', 'failed'].includes(t.status))",
      )
    end
  end

  it "deletes accepted disk-backed transfers on cancellation and on leaving" do
    join_both
    abort_accepted_transfer("cancel")
    abort_accepted_transfer("leave")
  end

  it "deletes completed disk-backed transfers on dismissal and on leaving without exporting" do
    join_both
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
    id = using_session(:alice) { send_file("dismiss-completed.dat", [0, 255, 128, 42]) }
    using_session(:bob) do
      expect_status(id, "pending")
      transfer_action("acceptFileTransfer", id)
      expect_status(id, "completed")
      expect(
        opfs_files
          .reject { |file| existing_paths.include?(file.fetch("path")) }
          .map { |file| file.fetch("size") },
      ).to eq([4])
      # Do not call getReceivedFile or Save: neither byte inspection nor export
      # should accidentally enable download-grace retention in this regression.
      transfer_action("dismissFileTransfer", id)
      wait_for_browser("!#{transfers}.some(t => t.id === #{id.to_json})")
      expect_no_opfs_files(existing_paths)
    end

    id = using_session(:alice) { send_file("leave-completed.dat", [0, 255, 128, 42]) }
    using_session(:bob) do
      expect_status(id, "pending")
      transfer_action("acceptFileTransfer", id)
      expect_status(id, "completed")
      expect(
        opfs_files
          .reject { |file| existing_paths.include?(file.fetch("path")) }
          .map { |file| file.fetch("size") },
      ).to eq([4])
      click_button(I18n.t("js.live.room.leave"))
      expect_no_opfs_files(existing_paths)
      wait_for_browser("!#{transfers}.some(t => t.id === #{id.to_json})")
    end
  end
end
