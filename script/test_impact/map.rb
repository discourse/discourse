# frozen_string_literal: true

require "digest"
require "json"
require "zlib"

module TestImpact
  # What each spec file depended on, built from the recorder's recordings:
  # the line ranges it ran of each file, the settings it read, the translation
  # keys and locales it looked up, the data files it read. And the specs a
  # diff's hunks reach.
  class Map
    Selection = Struct.new(:specs, :unmapped, :untested, keyword_init: true)

    INDEXES = %w[
      settings
      keys
      locales
      reads
      stylesheet_hash_reads
      cached_stylesheet_reads
      tables
      gems
    ].freeze

    SETTINGS_FILE = %r{\A(?:config/site_settings\.yml|plugins/[^/]+/config/settings\.yml)\z}
    LOCALE_FILE = %r{\A(?:plugins/[^/]+/)?config/locales/server\.([A-Za-z_]+)\.yml\z}
    QUNIT_TEST =
      %r{\A(?:frontend/[^/]+/tests(?!/helpers/)|plugins/[^/]+/test|(?:tmp/)?themes/[^/]+/test)/.*-test\.g?[jt]s\z}
    # Dependency changes can change any code path.
    DEPENDENCIES =
      %r{\A(?:Gemfile(?:\.lock)?|pnpm-lock\.yaml|pnpm-workspace\.yaml|(?:.+/)?package\.json)\z}
    MIGRATION = %r{\A(?:plugins/[^/]+/)?db/(?:post_)?migrate/[^/]+\.rb\z}
    # Test support no test ran, documentation, which runs nowhere, type tests,
    # which only the type checker reads, and the schema dump: the test
    # database is migrated, and CI checks the dump in a step of its own. Also
    # what the Tests workflow ignores or never runs: the migrations tooling,
    # import and benchmark scripts, linter and editor configuration.
    NOT_RUN =
      %r{
        \A(?:
          frontend/[^/]+/(?:tests|type-tests)/ | plugins/[^/]+/test/ | docs/ | db/structure\.sql\z |
          migrations/ | script/(?:import_scripts|bulk_import|benchmarks)/ | bin/qunit\z |
          \.devcontainer/ | \.github/(?:labeler|dependabot)\.yml\z | CODEOWNERS\z |
          \.rubocop\.yml\z | eslint\.config\.mjs\z
        ) | (?:\A|/)\.gitignore\z | \.md\z
      }x
    # Files that run without other code naming them, so a new one can
    # change what existing specs do.
    LOADED_BY_CONVENTION =
      %r{\Aconfig/initializers/|/(?:pre-|instance-|api-)?initializers/|/connectors/|-route-map\.g?[jt]s\z}
    PLUGIN = %r{\Aplugins/([^/]+)/}
    BROWSER_SOURCE = %r{\A(?:frontend/discourse/app/|plugins/[^/]+/(?:admin/)?assets/javascripts/)}
    STYLE = /\.(?:css|scss|sass)\z/
    PLUGIN_IMPLEMENTATION =
      %r{\Aplugins/[^/]+/(?:(?:app|lib)/.*\.rb|config/locales/client\..+\.yml)\z}
    JS_SOURCE = /\.g?[jt]s\z/

    # `commit` is the commit the recordings ran on, whose line numbers the map
    # has.
    def self.build(recording_paths, commit: nil, branch: nil, image: nil)
      specs = []
      spec_ids = {}
      empty_specs = {}
      missed_references = {}
      css = Hash.new { |h, path| h[path] = Hash.new { |lines, line| lines[line] = Set.new } }
      ranges = Hash.new { |h, path| h[path] = Hash.new { |r, range| r[range] = Set.new } }
      methods = Hash.new { |h, path| h[path] = Set.new }
      boot = Hash.new { |h, path| h[path] = Set.new }
      gems = Hash.new { |h, kind| h[kind] = Set.new }
      consumers = Hash.new { |hash, name| hash[name] = Set.new }
      registry_lookups = Hash.new { |hash, name| hash[name] = Set.new }
      backend_references = Hash.new { |hash, name| hash[name] = Set.new }
      browser_references = Hash.new { |hash, name| hash[name] = Set.new }
      seconds = Hash.new(0.0)
      indexes = INDEXES.to_h { |kind| [kind, Hash.new { |h, name| h[name] = Set.new }] }

      recording_paths.each do |path|
        Zlib::GzipReader.open(path) do |gz|
          gz.each_line do |line|
            entry = JSON.parse(line)
            if entry["plugin_consumers"]
              entry["plugin_consumers"].each { |name, list| consumers[name].merge(list) }
              Hash(entry["registry_lookups"]).each do |name, locations|
                registry_lookups[name].merge(locations)
              end
              if backend_references && entry["backend_references"]
                entry["backend_references"].each do |name, paths|
                  backend_references[name].merge(paths)
                end
              else
                backend_references = nil
              end
              if browser_references && entry["browser_references"]
                entry["browser_references"].each do |name, paths|
                  browser_references[name].merge(paths)
                end
              else
                browser_references = nil
              end
              next
            end
            if entry["methods"]
              empty_specs.merge!(entry["empty_specs"] || {})
              entry["methods"].each { |file, list| methods[file].merge(list) }
              Hash(entry["boot"]).each { |file, list| boot[file].merge(list) }
              Hash(entry["gems"]).each { |kind, names| gems[kind].merge(names) }
              next
            end
            id = spec_ids[entry["spec"]] ||= (specs << entry["spec"]).size - 1
            if entry["spec"].match?(%r{(?:\A|/)spec/system/})
              # Every group for this spec must agree. Older recordings have no evidence.
              misses = entry.fetch("missed_references", {})
              if previous = missed_references[id]
                previous.each { |file, lines| lines.replace(lines & misses.fetch(file, [])) }
                previous.delete_if { |_, lines| lines.empty? }
              else
                missed_references[id] = misses
              end
            end
            seconds[id] += entry["seconds"].to_f
            entry["css"]&.each do |file, lines|
              lines.each { |number| css[file][number.to_s] << id }
            end
            entry["files"].each { |file, list| list.each { |range| ranges[file][range] << id } }
            INDEXES.each { |kind| Array(entry[kind]).each { |name| indexes[kind][name] << id } }
          end
        end
      end

      files = {}
      (ranges.keys | methods.keys | boot.keys).each do |file|
        files[file] = {
          "methods" => methods[file].to_a.sort,
          "boot" => boot[file].to_a.sort,
          "ranges" => ranges[file].map { |range, ids| [*range, ids.to_a.sort] }.sort,
        }
      end
      new(
        "missed_references" =>
          missed_references.reject { |_, paths| paths.empty? }.transform_keys(&:to_s),
        "commit" => commit,
        "branch" => branch,
        "image" => image,
        "plugin_consumers" => consumers.transform_values { |names| names.to_a.sort },
        "registry_lookups" => registry_lookups.transform_values { |locations| locations.to_a.sort },
        "backend_references" => backend_references&.transform_values { |paths| paths.to_a.sort },
        "browser_references" => browser_references&.transform_values { |paths| paths.to_a.sort },
        "specs" => specs,
        "empty_specs" => empty_specs.except(*specs),
        "seconds" => specs.each_index.map { |id| seconds[id].round(2) },
        "files" => files,
        "css" => css.transform_values { |lines| lines.transform_values { |ids| ids.to_a.sort } },
        "gem_sets" => gems.transform_values { |names| names.to_a.sort },
        **indexes.transform_values { |index| index.transform_values { |ids| ids.to_a.sort } },
      )
    end

    def self.load(path, retained: true, shadow: false)
      data = JSON.parse(Zlib::GzipReader.open(path, &:read))
      raise "incremental candidate is shadow only" if data["incremental_base"] && !shadow
      data.delete("retained") unless retained
      new(data)
    end

    def initialize(data)
      @data = data
      @specs = data["specs"]
      @backend_references =
        (data["backend_references"] || {}).transform_values do |paths|
          paths.group_by { |path, _| path[PLUGIN, 1] }
        end
      @browser_references = data["browser_references"]
      @missed_references = data["missed_references"] || {}
      @consumers = data["plugin_consumers"] || {}
      @files = data["files"]
      @indexes = INDEXES.to_h { |kind| [kind, data[kind] || {}] }
      @fallback_callers = {}
      apply_retained(data["retained"]) if data["retained"]
      @gem_sets = (data["gem_sets"] || {}).transform_values(&:to_set)
    end

    def with_retained(rows)
      self.class.new(@data.merge("retained" => rows))
    end

    def dump(path)
      Zlib::GzipWriter.open(path) { |gz| gz.write(JSON.generate(@data)) }
    end

    # The commit the map's line numbers are from, if it was built with one.
    def commit
      @data["commit"]
    end

    def ensure_commit!
      raise "missing recording commit" unless commit&.match?(/\A[0-9a-f]{40}\z/)
      if !system("git", "cat-file", "-e", "#{commit}^{commit}", err: File::NULL) &&
           !system("git", "fetch", "--quiet", "--depth=1", "origin", commit)
        raise "cannot fetch the recording commit"
      end
    end

    def check_environment!(branch:, image:)
      raise "missing or different target branch" if branch.to_s.empty? || branch != @data["branch"]
      unless image.to_s.match?(/\Asha256:[0-9a-f]{64}\z/) && image == @data["image"]
        raise "missing or different test image digest"
      end
    end

    def css_callers(path, line)
      Array(@data.dig("css", path, line.to_s)).map { |id| @specs.fetch(id) }
    end

    def spec_count
      @specs.size
    end

    # The spec and test files the map recorded.
    def specs
      @specs
    end

    def specs_covering(paths)
      ids = Set.new
      paths.each do |path|
        ids.merge(@indexes["reads"][path] || [])
        ids.merge(@indexes["stylesheet_hash_reads"][path] || [])
        ids.merge(@indexes["cached_stylesheet_reads"][path] || [])
        @data.dig("css", path)&.each_value { |callers| ids.merge(callers) }
        @files.dig(path, "ranges")&.each { |_, _, callers| ids.merge(callers) }
      end
      ids.map { |id| @specs.fetch(id) }
    end

    # A recording can assign different numeric IDs to the same specs.
    def backend_coverage(paths)
      rows = (@specs & paths).to_h { |path| [path, []] }
      by_id = @specs.map { |path| rows[path] }
      @files.each do |path, file|
        file["ranges"].each do |first, last, ids|
          edge = ["files", path, first, last]
          ids.each { |id| by_id.fetch(id)&.push(edge) }
        end
      end
      @indexes.each do |kind, index|
        index.each do |name, ids|
          edge = [kind, name]
          ids.each { |id| by_id.fetch(id)&.push(edge) }
        end
      end
      rows
    end

    def runnable_files(paths, root: ".")
      empty = @data["empty_specs"] || {}
      paths.reject do |path|
        digest = empty[path]
        digest && Digest::SHA256.file(File.join(root, path)).hexdigest == digest
      end
    end

    # Recorded run time of the given spec files (all of them by default), in
    # seconds.
    def seconds(spec_paths = @specs)
      times = @data["seconds"] || []
      ids = @spec_ids ||= @specs.each_with_index.to_h
      spec_paths.sum { |spec| (id = ids[spec]) ? times[id].to_f : 0.0 }
    end

    # Changed spec and QUnit test files are selected as they are. A hunk in a recorded file
    # selects the specs that ran the methods it touches; one that touches no
    # method and nothing that ran (constants, associations, validations: code
    # that only runs at load) selects every spec that ran the file. A method
    # no spec ran selects nothing and is reported as untested.
    #
    # A hunk in a settings file selects the specs that read the setting it is
    # in, and one in a server locale file the specs that looked up its key (or
    # a key above or below it), in that locale unless it is English, which
    # every locale falls back to; either also selects the specs that read the
    # file. Other files select the specs that read them. Test support,
    # documentation and type tests no spec ran or read select nothing, and so
    # does deleting a file no spec loaded or read. Dependency changes, and
    # changes to methods that ran at boot, are reported as outside the map. A
    # migration selects the specs that queried the tables it names. A new file
    # selects the specs that read files beside it and is reported as untested,
    # unless it runs by convention, which is outside the map.
    #
    # `source` returns a changed file's content before the change, for the
    # settings and keys its hunks fall in. `translate` takes a recorded file
    # and hunks in the base's line numbers and returns them in the map's, for a
    # base other than the commit the map was recorded at (Diff.translator).
    def select(
      changes,
      css_source: nil,
      scope_stylesheets: false,
      include_registry_lookups: false,
      scope_system: false,
      scope_backend: false,
      source: ->(_path) {},
      translate: ->(_path, hunks) { hunks }
    )
      ids = Set.new
      expanded = Set.new
      specs = Set.new
      unmapped = []
      untested = []

      changes = pair_conversions(changes)
      changes.each do |change|
        path = change.new_path || change.old_path
        paths = [change.old_path, change.new_path].compact.uniq
        # A whole-file reader depends on the edit even when another test
        # recorded executable ranges in the same file.
        paths.each do |name|
          ids.merge(@indexes["reads"][name] || [])
          ids.merge(@indexes["cached_stylesheet_reads"][name] || []) if scope_stylesheets
          if (readers = @indexes["stylesheet_hash_reads"][name])
            manager = "spec/lib/stylesheet/manager_spec.rb"
            if scope_stylesheets && @specs.include?(manager)
              specs << manager
            else
              ids.merge(readers)
            end
          end
        end
        # A reused browser can depend on driver options without running setup.
        ids.merge(system_spec_ids) if paths.include?("spec/support/system/driver.rb")
        if path.end_with?("_spec.rb") || QUNIT_TEST.match?(path)
          specs << change.new_path if change.new_path
          next
        end

        if path == "Gemfile.lock" && @gem_sets.any? && change.old_path &&
             (lines = source.call(change.old_path))
          reached = gems_reached(gems_changed(lines.lines, change.hunks, change.added))
          reached ? ids.merge(reached) : unmapped << path
          next
        end

        paths.each do |name|
          next if NOT_RUN.match?(name)
          next unless (plugin = name[PLUGIN, 1])
          browser = STYLE.match?(name) || JS_SOURCE.match?(name)
          scoped = @browser_references && PLUGIN_IMPLEMENTATION.match?(name)
          if (browser || scoped) && @browser_references && expanded.add?([plugin, :browser])
            add_browser_consumers(plugin, ids, specs)
          end
          next if browser && @browser_references
          next unless expanded.add?([plugin, browser, scoped])
          add_plugin_consumers(
            plugin,
            ids,
            specs,
            browser:,
            scoped:,
            include_registry_lookups:,
            scope_system: scoped && scope_system,
            scope_backend: scoped && scope_backend,
          )
        end

        if DEPENDENCIES.match?(path)
          unmapped << path
          next
        end

        if MIGRATION.match?(path)
          touched =
            tables_named([change.added, change.old_path && source.call(change.old_path)].join("\n"))
          touched.empty? ? unmapped << path : ids.merge(touched)
          next
        end

        old = change.old_path
        lines = old && (SETTINGS_FILE.match?(old) || LOCALE_FILE.match?(old)) && source.call(old)
        if lines
          lines = lines.lines
          reached =
            if SETTINGS_FILE.match?(old)
              settings_reached(lines, change.hunks)
            else
              keys_reached(lines, change.hunks, old[LOCALE_FILE, 1])
            end
          reached ? ids.merge(reached) : unmapped << path
          next
        end

        file = old && @files[old]
        if css_source && (callers = css_selection(change, css_source))
          ids.merge(callers)
          next
        end
        if STYLE.match?(path) || missing_browser_coverage?(path, file)
          paths.each do |name|
            # Maps predating the graph cannot narrow browser coverage by plugin.
            plugin = @data.key?("plugin_consumers") ? name[PLUGIN, 1] : nil
            tests = plugin_tests(plugin, browser: true)
            tests.empty? ? unmapped << name : ids.merge(tests)
          end
          next
        end
        if !old
          # A new file runs when something loads it: a change to existing
          # code, which selects its own specs, or a new spec. What loads
          # files by globbing their directory read the ones beside it.
          if LOADED_BY_CONVENTION.match?(path)
            unmapped << path
          else
            ids.merge(sibling_readers(path))
            untested << "#{path}: new, selected through what loads it" if !NOT_RUN.match?(path)
          end
          next
        end
        # A map recorded after a rename landed knows the file by its new path,
        # where the old side's line numbers don't apply.
        renamed = !file && change.new_path != old && @files[change.new_path]
        file ||= renamed
        if !file
          unmapped << path if !@data.dig("reads", old) && change.new_path && !NOT_RUN.match?(path)
          next
        end
        # A rename or mode change: the constant's path is what moved.
        if change.hunks.empty? || renamed
          file["ranges"].each { |_, _, spec_ids| ids.merge(spec_ids) }
          next
        end
        translate
          .call(old, change.hunks)
          .each do |first, last|
            touched = file["methods"].select { |s, e| s <= last && e >= first }
            # JavaScript functions nest (closures, classes, module wrappers):
            # what a hunk changes is the innermost ones it falls in.
            innermost =
              touched.reject do |s, e|
                touched.any? { |ts, te| [ts, te] != [s, e] && ts >= s && te <= e }
              end
            # Boot ran it before any spec, so no spec is charged with it.
            unmapped << path if innermost.any? { |range| file["boot"]&.include?(range) }
            if innermost.any?
              reached = file["ranges"].select { |s, e, _| innermost.include?([s, e]) }
              reached.each { |_, _, spec_ids| ids.merge(spec_ids) }
              untested << "#{old}:#{first}-#{last}" if reached.empty?
            end

            outside = (first..last).reject { |line| touched.any? { |s, e| line.between?(s, e) } }
            next if outside.empty?
            reached =
              file["ranges"].select { |s, e, _| outside.any? { |line| line.between?(s, e) } }
            # A retained hit alone must not suppress the full-file fallback.
            fresh = @data["files"].fetch(old)["ranges"]
            if reached.empty? || (fresh != file["ranges"] && (fresh & reached).empty?)
              reached = file["ranges"]
              ids.merge(@fallback_callers[old] || [])
            end
            reached.each { |_, _, spec_ids| ids.merge(spec_ids) }
          end
      end

      specs.merge(ids.map { |id| @specs[id] })
      Selection.new(specs: specs.to_a.sort, unmapped: unmapped.uniq.sort, untested: untested)
    end

    private

    # Keep the full recording intact so the next build can discard this layer.
    def apply_retained(rows)
      @files = @files.dup
      @indexes["reads"] = @indexes["reads"].dup
      ids = @specs.each_with_index.to_h
      ranges = Hash.new { |hash, path| hash[path] = [] }
      rows.each do |spec, edges|
        id = ids.fetch(spec)
        edges.each do |kind, path, first, last|
          if kind == "fallback"
            (@fallback_callers[path] ||= []) << id
          elsif kind == "reads"
            @indexes["reads"][path] = Array(@indexes["reads"][path]) | [id]
          else
            ranges[path] << [first, last, [id]]
          end
        end
      end
      ranges.each do |path, extra|
        file = @files[path]
        next unless file
        @files[path] = file.merge("ranges" => file["ranges"] + extra)
      end
    end

    # Only replace literal values in the leading declarations of an existing
    # class rule. Insertions and new selectors can match previously unseen elements.
    CSS_DECLARATION = /\A  ([a-z][a-z-]*): [a-zA-Z0-9.%# -]+;\z/
    CSS_CLASS = /\A\.[a-zA-Z_][\w-]* \{\z/

    def css_selection(change, css_source)
      path = change.old_path
      unless path && path == change.new_path && path.start_with?("app/assets/stylesheets/common/")
        return
      end
      return unless change.replacements && change.hunks.any? && @data.dig("css", path)
      lines = css_source.call(path)&.lines(chomp: true)
      return unless lines
      added = change.added.lines(chomp: true)
      return unless added.size == change.hunks.sum { |first, last| last - first + 1 }

      callers = Set.new
      change.hunks.each do |first, last|
        (first..last).each do |number|
          selector = css_selector(lines, number, added.shift)
          return nil unless selector

          # Selector and declaration mappings can have different callers.
          [selector, number].each do |line|
            hits = @data["css"][path][line.to_s]
            return nil if !hits || hits.empty?
            callers.merge(hits)
          end
        end
      end
      callers.merge(unmeasured_browser_tests)
    end

    def css_selector(lines, number, replacement)
      property = lines[number - 1]&.[](CSS_DECLARATION, 1)
      return unless property && property == replacement[CSS_DECLARATION, 1]
      selector = number - 1
      selector -= 1 while selector.positive? && CSS_DECLARATION.match?(lines[selector - 1])
      return unless selector.positive? && CSS_CLASS.match?(lines[selector - 1])
      return if selector > 1 && lines[selector - 2].rstrip.end_with?(",")
      selector
    end

    def unmeasured_browser_tests
      @unmeasured_browser_tests ||=
        begin
          measured = Set.new
          @data["css"].each_value { |lines| lines.each_value { |ids| measured.merge(ids) } }
          plugin_tests(nil, browser: true).reject { |id| measured.include?(id) }
        end
    end

    def missing_browser_coverage?(path, file)
      return false unless BROWSER_SOURCE.match?(path) && JS_SOURCE.match?(path)
      return false if LOADED_BY_CONVENTION.match?(path)
      recorded = file || @files[path]
      !recorded || recorded["ranges"].empty?
    end

    # Test references end at the test. Only production imports propagate.
    def add_browser_consumers(plugin, ids, specs)
      seen = Set[plugin]
      pending = [plugin]
      while (name = pending.pop)
        @browser_references
          .fetch(name, [])
          .each do |path, kind|
            if QUNIT_TEST.match?(path) || path.end_with?("_spec.rb")
              specs << path
              next
            end
            consumer = path[PLUGIN, 1]
            ranges = @files.dig(path, "ranges") || []
            ranges.each { |_, _, callers| ids.merge(callers) }
            next if seen.include?(consumer)
            ids.merge(owned_browser_tests.fetch(consumer, [])) if kind == "import" || ranges.empty?
            if kind == "import"
              seen << consumer
              pending << consumer
            end
          end
      end
    end

    def owned_browser_tests
      @owned_browser_tests ||=
        @specs.each_index.group_by do |id|
          spec = @specs[id]
          spec[PLUGIN, 1] if QUNIT_TEST.match?(spec) || spec.include?("/spec/system/")
        end
    end

    def add_plugin_consumers(
      plugin,
      ids,
      specs,
      browser:,
      scoped:,
      include_registry_lookups:,
      scope_system:,
      scope_backend:
    )
      seen = Set[plugin]
      pending = [plugin]
      while (name = pending.pop)
        if include_registry_lookups && !browser
          # Warm lookups can skip every integration method that populated the cache.
          @data
            .dig("registry_lookups", name)
            &.each do |file, line|
              @files
                .dig(file, "ranges")
                &.each { |first, _, callers| ids.merge(callers) if first == line }
            end
        end
        @consumers
          .fetch(name, [])
          .each do |consumer|
            next if consumer == plugin
            first_visit = seen.add?(consumer)
            pending << consumer if first_visit
            references = @backend_references.dig(name, consumer)
            if browser || !references
              ids.merge(plugin_tests(consumer, browser:))
              next
            end

            # Ruby integrations can reach system specs. QUnit runs against
            # browser modules, so follow its own imports and references.
            if first_visit
              @owned_tests ||= @specs.each_index.group_by { |id| @specs[id][PLUGIN, 1] }
              owned = @owned_tests.fetch(consumer, [])
              browser_callers = scope_system ? [] : plugin_tests(consumer, browser: true)
              # A spec-only reference does not make the entire plugin a caller.
              if (scope_system || scope_backend) &&
                   (name != plugin || references.all? { |path, _| path.end_with?("_spec.rb") })
                owned =
                  owned.reject { |id| system_spec_ids.include?(id) ? scope_system : scope_backend }
              elsif scope_system
                owned = direct_consumer_specs(owned, references)
              end
              if scoped
                owned = owned.reject { |id| QUNIT_TEST.match?(@specs[id]) }
                browser_callers = browser_callers.reject { |id| QUNIT_TEST.match?(@specs[id]) }
              end
              ids.merge(owned)
              ids.merge(browser_callers)
            end
            references.each do |path, line|
              if path.include?("/spec/") && path.end_with?("_spec.rb") &&
                   (path.include?("/spec/system/") ? scope_system : scope_backend)
                specs << path
              end
              ids.merge(@indexes["reads"][path] || [])
              @files
                .dig(path, "ranges")
                &.each do |first, last, callers|
                  next unless line.zero? || line.between?(first, last)
                  # Browser imports follow their own graph. Only indirect Ruby
                  # edges use statement and provider coverage.
                  if scope_system && name != plugin
                    callers =
                      if line.zero?
                        without_system_specs(callers)
                      else
                        callers.reject do |id|
                          @missed_references.dig(id.to_s, path)&.include?(line) ||
                            missing_provider_coverage?(name, id)
                        end
                      end
                  end
                  ids.merge(callers)
                end
            end
          end
      end
    end

    # Keep all owned system specs unless the recording covers every integration
    # file and at least one of the consumer's system specs exercised one.
    def direct_consumer_specs(owned, references)
      callers = Set.new
      references
        .map(&:first)
        .uniq
        .each do |path|
          next if path.end_with?("_spec.rb") || QUNIT_TEST.match?(path)
          ranges = @files.dig(path, "ranges")
          return owned unless ranges&.any? { |_, _, ids| ids.any? }
          ranges.each { |_, _, ids| callers.merge(ids) }
          callers.merge(@indexes["reads"][path] || [])
        end
      return owned unless owned.any? { |id| system_spec_ids.include?(id) && callers.include?(id) }

      owned.reject { |id| system_spec_ids.include?(id) && !callers.include?(id) }
    end

    # A transitive reference can check a plugin constant without ever running
    # the provider. Only narrow shadow predictions for measured providers.
    def missing_provider_coverage?(plugin, id)
      return false unless @data.key?("missed_references") && system_spec_ids.include?(id)

      @provider_callers ||= ruby_system_callers
      callers = @provider_callers[plugin]
      callers && !callers.include?(id)
    end

    def ruby_system_callers
      groups = {}
      @files.each do |path, file|
        next unless path.end_with?(".rb") && !path.include?("/spec/")
        next unless (owner = path[PLUGIN, 1])
        callers = groups[owner] ||= Set.new
        file["ranges"].each { |_, _, ids| callers.merge(ids) }
      end
      groups.transform_values! { |ids| ids & system_spec_ids }
      groups.reject { |_, ids| ids.empty? }
    end

    def system_spec_ids
      @system_spec_ids ||=
        @specs.each_index.select { |id| @specs[id].match?(%r{(?:\A|/)spec/system/}) }.to_set
    end

    def without_system_specs(ids)
      ids.reject { |id| system_spec_ids.include?(id) }
    end

    # Include foreign specs that executed the plugin even if they never named it.
    def plugin_tests(plugin, browser:)
      @plugin_tests ||=
        begin
          groups = Hash.new { |hash, name| hash[name] = Set.new }
          @specs.each_with_index { |spec, id| groups[spec[PLUGIN, 1]] << id }
          @files.each do |path, file|
            next unless (owner = path[PLUGIN, 1])
            file["ranges"].each { |_, _, ids| groups[owner].merge(ids) }
          end
          groups[nil] = @specs.each_index.to_set
          groups
        end
      ids = @plugin_tests[plugin]
      return ids unless browser
      @browser_tests ||= {}
      @browser_tests[plugin] ||= ids.select do |id|
        QUNIT_TEST.match?(@specs[id]) || @specs[id].match?(%r{(?:\A|/)spec/system/})
      end
    end

    # A file converted between JavaScript and TypeScript changes too much
    # for git to see a rename: the deletion and addition become one.
    def pair_conversions(changes)
      deleted =
        changes
          .select { |c| !c.new_path && JS_SOURCE.match?(c.old_path) }
          .group_by { |c| c.old_path.sub(JS_SOURCE, "") }
          .transform_values(&:first)
      paired = []
      converted =
        changes.filter_map do |c|
          next c if c.old_path || !JS_SOURCE.match?(c.new_path)
          before = deleted[c.new_path.sub(JS_SOURCE, "")] or next c
          paired << before
          Diff::Change.new(
            old_path: before.old_path,
            new_path: c.new_path,
            hunks: [],
            added: c.added,
          )
        end
      converted - paired
    end

    def sibling_readers(path)
      dir = File.dirname(path)
      @indexes["reads"].each_with_object(Set.new) do |(read, ids), readers|
        readers.merge(ids) if File.dirname(read) == dir
      end
    end

    # The specs that queried a table a migration names, by name in its SQL or
    # its schema calls, or as a model class in a data change (`Post` for
    # posts). Over-selecting on a word that happens to be a table is fine.
    def tables_named(text)
      # Chat::Message is chat_messages.
      namespaced = text.scan(/\b[A-Z]\w*(?:::[A-Z]\w*)+/).map { |name| name.delete(":") }
      words = (text.scan(/\b[A-Za-z_]\w*\b/) + namespaced).uniq
      names =
        words.flat_map do |word|
          next [word] if word.match?(/\A[a-z_0-9]+\z/)
          next [] if !word.match?(/\A[A-Z][A-Za-z0-9]*\z/)
          snake = word.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
          [snake.sub(/y\z/, "ies"), snake.sub(/(s|x|ch|sh)\z/, '\1es'), "#{snake}s"]
        end
      names.uniq.flat_map { |name| @indexes["tables"][name] || [] }
    end

    # The gems whose entries a Gemfile.lock diff changes, or nil when it
    # changes anything else (Ruby version, platforms, Bundler, a git or path
    # source). A dependency line belongs to the gem above it.
    def gems_changed(lines, hunks, added)
      section = nil
      current = nil
      owners =
        lines.map do |line|
          section = line.strip if line.match?(/\A[A-Z]/)
          if line.strip.empty?
            :blank
          elsif !%w[GEM CHECKSUMS DEPENDENCIES].include?(section)
            nil
          elsif line.match?(/\A {6}\S/)
            current
          elsif line =~ /\A {2}(?: {2})?([\w.-]+)(?: \(.*|!)?\n?\z/
            current = $1
          end
        end
      touched = hunks.flat_map { |first, last| owners[(first - 1)...[last, lines.size].min] }
      touched.delete(:blank)
      return if touched.include?(nil)
      added = added.each_line.filter_map { |line| line[/\A {2}(?: {2})?([\w.-]+) \(/, 1] }
      (touched + added).to_set
    end

    # Specs that ran a changed gem. nil when one ran at boot or has a native
    # extension (whose C code Coverage doesn't see), or when it loaded but no
    # spec ran its methods. A gem the suite never loaded selects nothing.
    def gems_reached(gems)
      return if !gems
      loaded = gems.select { |gem| @gem_sets["loaded"]&.include?(gem) }
      unseen =
        loaded.any? do |gem|
          @gem_sets["boot"]&.include?(gem) || @gem_sets["native"]&.include?(gem) ||
            !@indexes["gems"][gem]
        end
      return if unseen
      loaded.flat_map { |gem| @indexes["gems"][gem] }.to_set
    end

    # nil when a hunk touches a category rather than a setting.
    def settings_reached(lines, hunks)
      paths = Yaml.key_paths(lines)
      names = hunk_paths(paths, hunks).map { |path| path&.split(".")&.[](1) }
      return if names.include?(nil)
      names.uniq.flat_map { |name| @indexes["settings"][name] || [] }
    end

    # nil when a hunk touches the locale's root.
    def keys_reached(lines, hunks, locale)
      paths = Yaml.key_paths(lines)
      keys = hunk_paths(paths, hunks).map { |path| path&.split(".", 2)&.[](1) }
      return if keys.include?(nil)
      reached =
        keys.uniq.flat_map do |key|
          @indexes["keys"].flat_map do |looked_up, spec_ids|
            related =
              looked_up == key || key.start_with?("#{looked_up}.") ||
                looked_up.start_with?("#{key}.")
            related ? spec_ids : []
          end
        end
      return reached if locale == "en"
      reached & (@indexes["locales"][locale] || [])
    end

    # The key path of each changed line that has one (blank and comment lines
    # have none).
    def hunk_paths(paths, hunks)
      hunks
        .flat_map { |first, last| (first..last).map { |line| paths[line - 1] } }
        .compact
        .then { |found| found.empty? ? [nil] : found }
    end
  end

  # Key paths of a YAML file's lines, by indentation: enough for the plain
  # nested mappings of settings and locale files.
  module Yaml
    KEY = /\A( *)(?:"([^"]+)"|'([^']+)'|([^\s#'"\-][^:#]*?)):(?:\s|\z)/
    BLOCK_SCALAR = /\A[|>][-+0-9]*\s*(?:#.*)?\z/

    def self.key_paths(lines)
      stack = []
      block_indent = nil
      lines.map do |line|
        indent = line[/\A */].size
        stripped = line.strip
        if block_indent
          next stack.map(&:last).join(".") if stripped.empty? || indent > block_indent
          block_indent = nil
        end
        next if stripped.empty? || stripped.start_with?("#")

        match = KEY.match(line)
        if match
          stack.pop while stack.any? && stack.last[0] >= indent
          stack << [indent, (match[2] || match[3] || match[4]).strip]
          rest = line[match.end(0)..].to_s.strip
          block_indent = indent if BLOCK_SCALAR.match?(rest)
        end
        stack.map(&:last).join(".")
      end
    end
  end

  # One job of .github/workflows/tests.yml, named BUILD_TYPE/TARGET, and what
  # it runs of a selection.
  class Job
    # Only browser jobs with a complete inventory before external checkouts.
    PRECHECK = %w[frontend/core system/core system/chat system/core-plugins].freeze

    # bin/qunit filters by path in the test page's URL, which allows 8KB.
    QUNIT_FILTER_LIMIT = 7 * 1024

    def initialize(name)
      @build_type, @target = name.split("/", 2)
      @name = name
      if name == "frontend/plugins-and-themes"
        @suites = [Job.new("frontend/plugins"), Job.new("frontend/themes")]
      end
    end

    def test_files(root = ".")
      return @suites.flat_map { |suite| suite.test_files(root) } if @suites
      directory =
        case @target
        when "core"
          @build_type == "frontend" ? "frontend/discourse/tests" : "spec"
        when "themes"
          if @build_type == "frontend"
            "{themes,tmp/themes}/*/test"
          else
            "{themes,tmp/themes}/*/spec/system"
          end
        else
          @build_type == "frontend" ? "plugins/*/test" : "plugins/*/spec"
        end
      pattern = @build_type == "frontend" ? "*-test.{js,gjs,ts,gts}" : "*_spec.rb"
      files = Dir.glob("#{directory}/**/#{pattern}", base: root)
      # The core build excludes tests/helpers from its test module wrappers.
      @build_type == "frontend" ? files.grep(Map::QUNIT_TEST) : files
    end

    # ["full" | "none" | "list", reason, files]. `recorded` is every spec and
    # test file in the map: a job none of them belong to wasn't recorded.
    def run(selection, recorded:, bundled:, exists:, available: [])
      if @suites
        files = []
        @suites.each do |suite|
          result = suite.run(selection, recorded:, bundled:, exists:, available:)
          return result if result.first == "full"
          files.concat(result.last)
        end
        return "none", "nothing selected for #{@name}", [] if files.empty?
        return "list", "#{files.size} of the job's paths", files
      end

      if selection.unmapped.any?
        return "full", "outside the map: #{selection.unmapped.first(5).join(", ")}", []
      end
      if recorded.none? { |path| runs?(path, bundled) }
        return "full", "the map records no tests for #{@name}", []
      end
      # A map cannot select a test it has never seen, including files added
      # to the base or an external plugin after the recording.
      candidates = selection.specs | (available - recorded)
      files = candidates.select { |path| runs?(path, bundled) && exists.call(path) }
      return "none", "nothing selected for #{@name}", [] if files.empty?
      count = files.size
      if @name == "frontend/plugins"
        # Each plugin test page has its own URL budget.
        files =
          files
            .group_by { |file| file.split("/")[1] }
            .flat_map do |plugin, paths|
              if paths.sum { |file| file.bytesize + 1 } > QUNIT_FILTER_LIMIT
                ["plugins/#{plugin}/test"]
              else
                paths
              end
            end
      elsif @build_type == "frontend" && files.sum { |file| file.size + 1 } > QUNIT_FILTER_LIMIT
        return "full", "#{files.size} test files are too many to filter by path", []
      end
      ["list", "#{count} of the job's files", files]
    end

    def runs?(path, bundled)
      return @suites.any? { |suite| suite.runs?(path, bundled) } if @suites
      plugin = path[%r{\Aplugins/([^/]+)/}, 1]
      spec = path.end_with?("_spec.rb")
      system = path.start_with?("spec/system/") || path.include?("/spec/system/")
      case [@build_type, @target]
      in ["backend", "core"]
        spec && path.start_with?("spec/") && !system
      in ["backend", "plugins"]
        spec && plugin && !system
      in ["system", "core"]
        spec && path.start_with?("spec/system/")
      in ["system", "themes"]
        spec && system && path.match?(%r{\A(?:tmp/)?themes/})
      in ["system", "chat"]
        spec && plugin == "chat" && system
      in ["system", "core-plugins"]
        spec && system && bundled.include?(plugin) && plugin != "chat"
      in ["system", "official-plugins"]
        spec && system && plugin && !bundled.include?(plugin)
      in ["frontend", "core"]
        !spec && path.start_with?("frontend/")
      in ["frontend", "plugins"]
        !spec && plugin
      in ["frontend", "themes"]
        !spec && path.match?(%r{\A(?:tmp/)?themes/[^/]+/test/})
      end
    end
  end

  module Diff
    Change = Struct.new(:old_path, :new_path, :hunks, :added, :replacements, keyword_init: true)

    # `git diff -U0` output: each file's old path, new path (nil when added
    # or deleted), the old-side line range of each hunk and the added lines'
    # text. A pure insertion covers the lines on either side of it.
    def self.parse(text)
      changes = []
      text.each_line(chomp: true) do |line|
        case line
        when %r{\Adiff --git a/(.+) b/(.+)\z}
          changes << Change.new(
            old_path: $1,
            new_path: $2,
            hunks: [],
            added: +"",
            replacements: true,
          )
        when /\A\+/
          # Before the first hunk it's the +++ header.
          changes.last.added << line[1..] << "\n" if changes.last.hunks.any?
        when /\Anew file mode /
          changes.last.old_path = nil
        when /\Adeleted file mode /
          changes.last.new_path = nil
        when /\A@@ -(\d+)(?:,(\d+))? [+]\d+(?:,(\d+))? /
          start = $1.to_i
          count = ($2 || "1").to_i
          changes.last.replacements = false if count != ($3 || "1").to_i
          changes.last.hunks << (count == 0 ? [start, start + 1] : [start, start + count - 1])
        end
      end
      changes
    end

    # The working tree's changes since its merge base with `base` (so
    # uncommitted changes count too), and a reader of files at that base.
    def self.against(base)
      merge_base = IO.popen(["git", "merge-base", base, "HEAD"], &:read).strip
      raise "no merge base with #{base}" if !$?.success?
      diff = IO.popen(["git", "diff", "-U0", "--no-color", "-M", merge_base], &:read)
      raise "git diff failed" if !$?.success?
      source = ->(path) do
        IO.popen(["git", "show", "#{merge_base}:#{path}"], err: File::NULL, &:read)
      end
      [parse(diff), source, merge_base]
    end

    # A line translation cannot tell whether a selector changed since recording.
    def self.css_source(base, commit)
      return unless commit && ENV["TEST_IMPACT_CSS_SELECT"] == "1"
      lambda do |path|
        next unless system("git", "diff", "--quiet", base, commit, "--", path, err: File::NULL)
        text = IO.popen(["git", "show", "#{base}:#{path}"], err: File::NULL, &:read)
        text if $?.success?
      end
    end

    # For Map#select: moves hunks in `from`'s line numbers to `to`'s, through
    # the file's changes between the two.
    def self.translator(from, to)
      diffs = {}
      lambda do |path, hunks|
        diff =
          diffs[path] ||= IO
            .popen(["git", "diff", "-U0", "--no-color", from, to, "--", path], &:read)
            .scan(/^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/)
            .map do |old_first, old_count, new_first, new_count|
              [old_first.to_i, (old_count || "1").to_i, new_first.to_i, (new_count || "1").to_i]
            end
        hunks.map { |first, last| [line_in(first, diff, :first), line_in(last, diff, :last)] }
      end
    end

    # A line's number after `diff` ([old first, old count, new first, new
    # count] per hunk). A line the diff changed becomes the start or end of
    # what replaced it, so a range over it widens to cover all of that.
    def self.line_in(line, diff, side)
      shift = 0
      diff.each do |old_first, old_count, new_first, new_count|
        if old_count == 0
          # Lines added after old_first.
          break if old_first >= line
          shift += new_count
        elsif old_first + old_count - 1 < line
          shift += new_count - old_count
        elsif old_first <= line
          return side == :first ? new_first : new_first + [new_count, 1].max - 1
        else
          break
        end
      end
      line + shift
    end
  end
end
