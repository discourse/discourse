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

  it "offers the shared participant action in the sidebar and video tile, but hides it for nonmembers and empty allowed groups" do
    join_both
    using_session(:alice) do
      row = "[data-link-name='live-participant-#{room.id}-#{bob.id}']"
      find(row).right_click
      within(menu) { expect(page).to have_css(send_button) }
      page.send_keys(:escape)
      find(row).hover
      find("#{row} .sidebar-section-hover-button").click
      within(menu) { expect(page).to have_css(send_button) }
      page.send_keys(:escape)

      find(".live-video-tile[data-user-id='#{bob.id}']").right_click
      within(menu) { expect(page).to have_css(send_button) }
      page.send_keys(:escape)
    end

    using_session(:bob) do
      find(".live-video-tile[data-user-id='#{alice.id}']").right_click
      within(menu) { expect(page).to have_no_css(send_button) }
      page.send_keys(:escape)
    end

    SiteSetting.live_file_transfer_allowed_groups = ""
    using_session(:alice) do
      page.refresh
      click_button(I18n.t("js.live.room.join"))
      expect(page).to have_css(".live-room-page__leave")
      find(".live-video-tile[data-user-id='#{bob.id}']").right_click
      within(menu) { expect(page).to have_no_css(send_button) }
      page.send_keys(:escape)
      row = "[data-link-name='live-participant-#{room.id}-#{bob.id}']"
      find(row).right_click
      within(menu) { expect(page).to have_no_css(send_button) }
      expect(
        page.evaluate_script(
          "Discourse.lookup('service:live-webrtc').canSendFile(#{room.id}, #{bob.id})",
        ),
      ).to eq(false)
    end
  end

  it "explains insufficient browser quota before accepting or allocating a disk file" do
    join_both
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
    id = using_session(:alice) { send_file("needs-space.bin", [1, 2, 3, 4, 5]) }
    using_session(:bob) do
      expect_status(id, "pending")
      # Simulate the advisory browser estimate only; RTC and OPFS remain native.
      page.execute_script(<<~JS)
        window.__quotaEstimateCalls = 0;
        navigator.storage.estimate = async () => {
          window.__quotaEstimateCalls++;
          return { quota: 100, usage: 99 };
        };
      JS
      transfer_action("acceptFileTransfer", id)
      expect_status(id, "failed")
      expect(page).to have_css(
        "[data-transfer-id='#{id}'] [role='alert']",
        text: I18n.t("js.live.file_transfer.storage_insufficient"),
      )
      expect(page.evaluate_script("window.__quotaEstimateCalls")).to eq(1)
      expect_no_opfs_files(existing_paths)
      expect(page.evaluate_script("window.__fileChannelEvidence.binaryReceived")).to eq(0)
      page.execute_script("delete navigator.storage.estimate")
    end
    using_session(:alice) do
      expect_status(id, "rejected")
      expect(page.evaluate_script("window.__fileChannelEvidence.binarySent")).to eq(0)
    end
  end

  it "requires acceptance before binary bytes and completes binary and empty files with matching bytes" do
    join_both
    bytes = [0, 255, 128, 13, 10, 0, 42] * 5000
    binary_wire_bytes = 0
    [["binary.dat", bytes], ["empty.dat", []]].each do |name, contents|
      # Prior exported files may still be retained by the download grace period.
      # Compare paths so expiry of an older export does not affect this transfer.
      existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
      id = using_session(:alice) { send_file(name, contents) }
      using_session(:alice) { expect_status(id, "waiting") }
      using_session(:bob) do
        expect_status(id, "pending")
        expect(opfs_files.map { |file| file.fetch("path") } - existing_paths).to eq([])
        expect(page.evaluate_script("window.__fileChannelEvidence.binaryReceived")).to eq(
          binary_wire_bytes,
        )
        expect(
          page.evaluate_script("#{transfers}.find(t => t.id === #{id.to_json}).blob == null"),
        ).to eq(true)
      end
      using_session(:alice) do
        expect(page.evaluate_script("window.__fileChannelEvidence.binarySent")).to eq(
          binary_wire_bytes,
        )
      end
      using_session(:bob) do
        page.execute_script(
          "window.__fileWatchSize = #{contents.length}; window.__fileMemoryCopies = []; window.__fileWatchMemory = true;",
        )
        transfer_action("acceptFileTransfer", id)
      end
      using_session(:alice) { expect_status(id, "completed") }
      using_session(:bob) do
        expect_status(id, "completed")
        page.execute_script("window.__fileWatchMemory = false")
        expect(page.evaluate_script("window.__fileMemoryCopies")).to eq([])
        expect(
          page.evaluate_script(
            "#{transfers}.some(t => t.id === #{id.to_json} && t.hasFile === true && !Object.hasOwn(t, 'blob'))",
          ),
        ).to eq(true)
        files = opfs_files.reject { |file| existing_paths.include?(file.fetch("path")) }
        expect(files.length).to eq(1)
        expect(files.first.fetch("size")).to eq(contents.length)
        # Explicit test/user reads are intentional; eager-read observation above
        # covers only receiving and completion, before getReceivedFile or Save.
        expect_received_bytes(id, contents)
        expect(
          page.evaluate_script(
            "#{transfers}.some(t => t.id === #{id.to_json} && t.hasFile === true && !Object.hasOwn(t, 'blob'))",
          ),
        ).to eq(true)
        page.driver.with_browser_page do |browser|
          download =
            browser.expect_download do
              find("[data-transfer-id='#{id}'] .live-file-transfer__save").click
            end
          expect(download.suggested_filename).to eq(name)
          expect(File.binread(download.path).bytes).to eq(contents)
        end
        expect(page.evaluate_script("window.__fileChannelEvidence.opened")).to be > 0
        received_wire_bytes = page.evaluate_script("window.__fileChannelEvidence.binaryReceived")
        if contents.empty?
          expect(received_wire_bytes).to eq(binary_wire_bytes)
        else
          expect(received_wire_bytes).to be >= bytes.length
        end
        binary_wire_bytes = received_wire_bytes
        transfer_action("dismissFileTransfer", id)
        wait_for_browser("!#{transfers}.some(t => t.id === #{id.to_json})")
        # Explicit export retains the backing file during the 30-second lazy
        # download grace period; do not wait out that timer in a browser spec.
        expect(opfs_files).to include(files.first)
      end
    end
  end

  it "propagates rejection and sender cancellation without sending binary data" do
    join_both
    existing_paths = using_session(:bob) { opfs_files.map { |file| file.fetch("path") } }
    rejected = using_session(:alice) { send_file("reject.dat", [0, 255]) }
    using_session(:bob) do
      expect_status(rejected, "pending")
      transfer_action("rejectFileTransfer", rejected)
      expect_status(rejected, "rejected")
      expect_no_opfs_files(existing_paths)
    end
    using_session(:alice) { expect_status(rejected, "rejected") }

    cancelled = using_session(:alice) { send_file("cancel.dat", [0, 255]) }
    using_session(:bob) { expect_status(cancelled, "pending") }
    using_session(:alice) do
      transfer_action("cancelFileTransfer", cancelled)
      expect_status(cancelled, "cancelled")
      expect(page.evaluate_script("window.__fileChannelEvidence.binarySent")).to eq(0)
    end
    using_session(:bob) do
      expect_status(cancelled, "cancelled")
      expect_no_opfs_files(existing_paths)
      expect(page.evaluate_script("window.__fileChannelEvidence.binaryReceived")).to eq(0)
    end
  end
end
