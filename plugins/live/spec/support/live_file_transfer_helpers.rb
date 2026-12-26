# frozen_string_literal: true

require "tmpdir"

module LiveFileTransferHelpers
  def join_room(user)
    sign_in(user)
    install_live_fake_media
    # Observe native channel traffic without replacing the transport or messages.
    page.driver.with_browser_page { |browser| browser.add_init_script(script: <<~JS) }
        window.__filePeers = [];
        window.__fileChannels = [];
        window.__fileChannelEvidence = { opened: 0, binarySent: 0, binaryReceived: 0, offersReceived: 0 };
        // Transparent observation, not replacement storage: native getFile()
        // must supply the completed File, with no JS Blob/File assembly or
        // eager whole-file read before the user explicitly reads or saves it.
        window.__fileMemoryCopies = [];
        for (const name of ["Blob", "File"]) {
          const Constructor = window[name];
          window[name] = new Proxy(Constructor, {
            construct(target, args, newTarget) {
              const result = Reflect.construct(target, args, newTarget);
              if (window.__fileWatchMemory && result.size === window.__fileWatchSize) {
                window.__fileMemoryCopies.push(`new ${name}`);
              }
              return result;
            }
          });
        }
        for (const method of ["arrayBuffer", "text"]) {
          const original = Blob.prototype[method];
          Blob.prototype[method] = function(...args) {
            if (window.__fileWatchMemory && this.size === window.__fileWatchSize) {
              window.__fileMemoryCopies.push(method);
            }
            return original.apply(this, args);
          };
        }
        const observed = new WeakSet();
        function observe(channel) {
          if (observed.has(channel)) { return; }
          observed.add(channel);
          window.__fileChannels.push(channel);
          channel.addEventListener("open", () => window.__fileChannelEvidence.opened++);
          channel.addEventListener("message", ({ data }) => {
            if (typeof data === "string") {
              try {
                if (JSON.parse(data).type === "offer") {
                  window.__fileChannelEvidence.offersReceived++;
                }
              } catch {}
            } else {
              window.__fileChannelEvidence.binaryReceived += data.byteLength ?? data.size;
              // Automate the real UI after native traffic begins, before a local
              // transfer can finish between Capybara polling intervals.
              const abort = window.__fileAbortOnBinary;
              if (abort) {
                window.__fileAbortOnBinary = null;
                setTimeout(async () => {
                  // Capture actual native handles before the action deletes them.
                  window.__fileBackingAtAbort = [];
                  try {
                    const root = await navigator.storage.getDirectory();
                    const directory = await root.getDirectoryHandle("live-file-transfers");
                    async function walk(parent, prefix = "") {
                      for await (const [name, handle] of parent.entries()) {
                        const path = `${prefix}${name}`;
                        if (handle.kind === "directory") {
                          await walk(handle, `${path}/`);
                        } else {
                          window.__fileBackingAtAbort.push(path);
                        }
                      }
                    }
                    await walk(directory);
                  } catch (error) {
                    window.__fileBackingError = `${error.name}: ${error.message}`;
                  }
                  const selector = abort === "leave"
                    ? ".live-room-page__leave"
                    : `[data-transfer-id='${abort}'] .live-file-transfer__cancel`;
                  document.querySelector(selector)?.click();
                }, 0);
              }
            }
          });
          const send = channel.send.bind(channel);
          channel.send = (data) => {
            if (typeof data !== "string") {
              window.__fileChannelEvidence.binarySent += data.byteLength ?? data.size;
            }
            return send(data);
          };
        }
        const PeerConnection = window.RTCPeerConnection;
        window.RTCPeerConnection = new Proxy(PeerConnection, {
          construct(target, args) {
            const peer = new target(...args);
            window.__filePeers.push(peer);
            peer.addEventListener("datachannel", ({ channel }) => observe(channel));
            const create = peer.createDataChannel.bind(peer);
            peer.createDataChannel = (...options) => {
              const channel = create(...options);
              observe(channel);
              return channel;
            };
            return peer;
          }
        });
      JS
    visit("/live/r/#{room.slug}")
    click_button(I18n.t("js.live.room.join"))
    expect(page).to have_css(".live-room-page__leave")
  end

  def join_both(sender_allowed: true)
    using_session(:alice) { join_room(alice) }
    using_session(:bob) { join_room(bob) }
    using_session(:alice) do
      if sender_allowed
        wait_for_browser(
          "Discourse.lookup('service:live-webrtc').canSendFile(#{room.id}, #{bob.id})",
        )
      end
      expect(
        page.evaluate_script("Discourse.lookup('service:current-user').live_can_send_files"),
      ).to eq(sender_allowed)
    end
    using_session(:bob) do
      wait_for_browser(<<~JS)
        (() => {
          const participants = Discourse.lookup("service:live-rooms").roomById(#{room.id})?.active_participants;
          return participants?.some(p => p.id === #{alice.id} && p.can_send_files === #{sender_allowed}) &&
            participants.some(p => p.id === #{bob.id} && p.can_send_files === false);
        })()
      JS
      expect(
        page.evaluate_script("Discourse.lookup('service:current-user').live_can_send_files"),
      ).to eq(false)
      expect(
        page.evaluate_script(
          "Discourse.lookup('service:live-webrtc').canSendFile(#{room.id}, #{alice.id})",
        ),
      ).to eq(false)
    end
  rescue RSpec::Expectations::ExpectationNotMetError
    %i[alice bob].each do |session|
      using_session(session) do
        warn "#{session} browser diagnostics: #{page.evaluate_script(<<~JS).to_json}"
          (() => {
            const service = Discourse.lookup("service:live-webrtc");
            return {
              allowed: Discourse.lookup("service:current-user").live_can_send_files,
              room: service.activeRoom,
              state: service.connectionStateFor(#{room.id}),
              evidence: window.__fileChannelEvidence,
              peers: window.__filePeers.map(p => ({
                connection: p.connectionState, ice: p.iceConnectionState,
                signaling: p.signalingState, sctp: p.sctp?.state,
                local: p.localDescription?.sdp?.split(String.fromCharCode(10)).filter(l => l.startsWith("a=candidate")),
                remote: p.remoteDescription?.sdp?.split(String.fromCharCode(10)).filter(l => l.startsWith("a=candidate")),
              })),
              channels: window.__fileChannels.map(c => ({ label: c.label, state: c.readyState, id: c.id })),
            };
          })()
        JS
      end
    end
    raise
  end

  def wait_for_browser(expression)
    wait_for_browser_condition("(#{expression}) === true")
  end

  def transfers
    "Discourse.lookup('service:live-webrtc').fileTransfers"
  end

  def expect_status(id, status)
    wait_for_browser(
      "#{transfers}.some(t => t.id === #{id.to_json} && t.status === #{status.to_json})",
    )
  end

  def send_file(name, bytes)
    find(".live-video-tile[data-user-id='#{bob.id}']").right_click
    within(menu) { find(send_button).click }
    expect(page).to have_css(".live-send-file-modal")
    Dir.mktmpdir("live-file-transfer") do |directory|
      path = File.join(directory, name)
      File.binwrite(path, bytes.pack("C*"))
      find(".live-send-file-modal input[type='file']").attach_file(path)
      expect(page).to have_no_css(".live-send-file-modal")
    end
    wait_for_browser("#{transfers}.some(t => t.name === #{name.to_json})")
    page.evaluate_script("#{transfers}.find(t => t.name === #{name.to_json}).id")
  end

  def transfer_action(action, id)
    css = {
      "acceptFileTransfer" => "accept",
      "rejectFileTransfer" => "reject",
      "cancelFileTransfer" => "cancel",
      "dismissFileTransfer" => "dismiss",
    }.fetch(action)
    find("[data-transfer-id='#{id}'] .live-file-transfer__#{css}").click
  end

  def expect_received_bytes(id, bytes)
    received = page.evaluate_async_script(<<~JS, id)
      const [id, done] = arguments;
      (async () => {
        const file = await Discourse.lookup("service:live-webrtc").getReceivedFile(id);
        return {
          nativeFile: file instanceof File,
          bytes: Array.from(new Uint8Array(await file.arrayBuffer())),
        };
      })().then(result => done(JSON.stringify(result)), error => {
        done(JSON.stringify({ error: `${error.name}: ${error.message}` }));
      });
    JS
    received = JSON.parse(received)
    expect(received).not_to have_key("error")
    expect(received.fetch("nativeFile")).to eq(true)
    expect(received.fetch("bytes")).to eq(bytes)
  end

  # Inspect native storage without creating either a directory or a file.
  # Recursion tolerates session-specific directories under the shared namespace.
  def opfs_files
    result = page.evaluate_async_script(<<~JS)
      const done = arguments[0];
      (async () => {
        const root = await navigator.storage.getDirectory();
        let directory;
        try {
          directory = await root.getDirectoryHandle("live-file-transfers");
        } catch (error) {
          if (error.name === "NotFoundError") { return []; }
          throw error;
        }
        const files = [];
        async function walk(parent, prefix = "") {
          for await (const [name, handle] of parent.entries()) {
            const path = `${prefix}${name}`;
            if (handle.kind === "directory") {
              await walk(handle, `${path}/`);
            } else {
              const file = await handle.getFile();
              files.push({ path, size: file.size });
            }
          }
        }
        await walk(directory);
        return files.sort((a, b) => a.path.localeCompare(b.path));
      })().then(files => done(JSON.stringify({ files })), error => {
        done(JSON.stringify({ error: `${error.name}: ${error.message}` }));
      });
    JS
    result = JSON.parse(result)
    expect(result).not_to have_key("error")
    result.fetch("files")
  end

  def expect_no_opfs_files(existing_paths = [])
    try_until_success(timeout: 15) do
      expect(opfs_files.reject { |file| existing_paths.include?(file.fetch("path")) }).to eq([])
    end
  end
end
