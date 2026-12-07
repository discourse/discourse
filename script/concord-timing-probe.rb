# frozen_string_literal: true

require "base64"
require "zlib"
require "mini_capybara_driver"

module ConcordTimingProbe
  INSTALL = <<~JS
    const concordTiming = (() => {
      const selector = ".hamburger-panel .menu-panel";
      const linkSelector = ".sidebar-section-link";
      const rows = [];
      const animations = [];
      const originalAnimate = Element.prototype.animate;
      let dropped = 0;
      let panelInserted = false;
      let linkInserted = false;
      const mark = (event, fields = {}) => {
        if (rows.length === 512) {
          dropped++;
          return;
        }
        rows.push({ event, now: performance.now(), timeline: document.timeline.currentTime, ...fields });
      };
      const state = ({ id, animation }) => ({
        id,
        startTime: animation.startTime,
        currentTime: animation.currentTime,
        playState: animation.playState,
      });
      function animate(keyframes, timing) {
        const animation = Reflect.apply(originalAnimate, this, arguments);
        if (this.matches(selector)) {
          const entry = { id: animations.length, animation };
          animations.push(entry);
          mark("animate", { ...state(entry), keyframes, timing });
          animation.ready.then(() => mark("ready", state(entry)), () => mark("ready-rejected", state(entry)));
          for (const event of ["finish", "cancel"]) {
            animation.addEventListener(event, () => mark(event, state(entry)), { once: true });
          }
        }
        return animation;
      }
      Element.prototype.animate = animate;

      const insertion = new MutationObserver(() => {
        const panel = document.querySelector(selector);
        if (panel && !panelInserted) {
          panelInserted = true;
          mark("panel-present", { classes: panel.className });
        }
        if (panel?.querySelector(linkSelector) && !linkInserted) {
          linkInserted = true;
          mark("link-present", { classes: panel.className });
          insertion.disconnect();
        }
      });
      insertion.observe(document.body, { childList: true, subtree: true });

      const frame = (timestamp, panel, left) => {
        mark("frame", {
          timestamp,
          classes: panel?.className,
          left,
          roundedLeft: left === null ? null : Math.round(left),
          width: left === null ? null : panel.offsetWidth,
          animations: animations.map(state),
        });
      };
      const finish = () => {
        insertion.disconnect();
        if (Element.prototype.animate === animate) {
          Element.prototype.animate = originalAnimate;
        }
        delete window.__concordTimingProbe;
        return JSON.stringify({ rows, dropped, originalFrames: window.__dcckFrames });
      };
      window.__concordTimingProbe = { finish };
      mark("viewport", {
        viewport: [innerWidth, innerHeight],
        visualViewport: [visualViewport.width, visualViewport.height, visualViewport.scale],
        screen: [screen.width, screen.height, screen.orientation.type],
        devicePixelRatio,
        visibility: document.visibilityState,
        focused: document.hasFocus(),
        reducedMotion: matchMedia("(prefers-reduced-motion: reduce)").matches,
      });
      return { mark, frame };
    })();
  JS

  RECORD = 'const record = () => {'
  HAS_LINK = 'if (panel?.querySelector(".sidebar-section-link")) {'
  SAMPLE = 'window.__dcckFrames.push(Math.round(panel.getBoundingClientRect().left));'
  CLICK = 'arguments[0].click();'
  private_constant :INSTALL, :RECORD, :HAS_LINK, :SAMPLE, :CLICK

  def execute_script(script, *args)
    return super unless script.include?("window.__dcckFrames = []")

    unless [RECORD, HAS_LINK, SAMPLE, CLICK].all? { script.include?(_1) }
      warn "[concord-timing] Recorder source changed"
      return super
    end

    instrumented = script.sub(RECORD, "const record = (timestamp) => {")
      .sub(HAS_LINK, <<~JS.chomp)
        const link = panel?.querySelector(".sidebar-section-link");
        if (!link) concordTiming.frame(timestamp, panel, null);
        if (link) {
      JS
      .sub(SAMPLE, <<~JS.chomp)
        const left = panel.getBoundingClientRect().left;
        window.__dcckFrames.push(Math.round(left));
        concordTiming.frame(timestamp, panel, left);
      JS
      .sub(CLICK, "concordTiming.mark('click');\n#{CLICK}")

    @concord_timing_probe = true
    super("#{INSTALL}\n#{instrumented}", *args)
  end

  def reset!
    if @concord_timing_probe
      @concord_timing_probe = false
      dump_concord_timing
    end
    super
  end

  private

  def dump_concord_timing
    trace = evaluate_script("window.__concordTimingProbe?.finish()")
    if trace
      parts = Base64.strict_encode64(Zlib.deflate(trace)).scan(/.{1,2000}/)
      parts.each_with_index do |part, index|
        $stdout.puts "[concord-timing] pid=#{Process.pid} #{index + 1}/#{parts.size} #{part}"
      end
    else
      warn "[concord-timing] Probe document is no longer active"
    end
  rescue StandardError => error
    warn "[concord-timing] Could not read trace (#{error.class})"
  end
end

MiniCapybaraDriver::CDPDriver.prepend(ConcordTimingProbe)
