defmodule KogenCredo.SpecGherkin do
  def parse_file!(path) do
    lines =
      path
      |> File.read!()
      |> String.replace("\r\n", "\n")
      |> String.split("\n")
      |> Enum.with_index(1)

    state = %{
      path: path,
      feature: nil,
      feature_tags: [],
      pending_tags: [],
      bg_steps: [],
      scenarios: [],
      mode: :header,
      in_doc: false,
      doc_indent: 0,
      doc_lines: [],
      in_examples: false
    }

    final = Enum.reduce(lines, state, &parse_line/2)
    if final.in_doc, do: raise("#{path}: unterminated docstring")
    if is_nil(final.feature), do: raise("#{path}: missing Feature header")

    final.scenarios
    |> Enum.reverse()
    |> Enum.flat_map(
      &expand_scenario(&1, Enum.reverse(final.bg_steps), final.feature, Path.basename(path))
    )
  end

  defp parse_line({raw, _line_no}, %{in_doc: true} = st) do
    trimmed = String.trim(raw)

    if trimmed == ~s(""") do
      doc = st.doc_lines |> Enum.reverse() |> Enum.join("\n")
      st |> put_step_doc(doc) |> Map.merge(%{in_doc: false, doc_lines: []})
    else
      stripped = strip_indent(raw, st.doc_indent)
      %{st | doc_lines: [stripped | st.doc_lines]}
    end
  end

  defp parse_line({raw, line_no}, st) do
    trimmed = String.trim(raw)

    cond do
      trimmed == "" or String.starts_with?(trimmed, "#") ->
        st

      trimmed == ~s(""") ->
        indent = String.length(raw) - String.length(String.trim_leading(raw))
        %{st | in_doc: true, doc_indent: indent, doc_lines: []}

      String.starts_with?(trimmed, "@") ->
        tags = trimmed |> String.split() |> Enum.filter(&String.starts_with?(&1, "@"))
        %{st | pending_tags: st.pending_tags ++ tags}

      String.starts_with?(trimmed, "Feature:") ->
        %{
          st
          | feature: String.trim(String.replace_prefix(trimmed, "Feature:", "")),
            feature_tags: st.pending_tags,
            pending_tags: [],
            mode: :feature
        }

      String.starts_with?(trimmed, "Background:") ->
        %{st | mode: :background, in_examples: false, pending_tags: []}

      String.starts_with?(trimmed, "Scenario Outline:") or
          String.starts_with?(trimmed, "Scenario:") ->
        outline? = String.starts_with?(trimmed, "Scenario Outline:")
        prefix = if outline?, do: "Scenario Outline:", else: "Scenario:"

        sc = %{
          name: String.trim(String.replace_prefix(trimmed, prefix, "")),
          line: line_no,
          outline?: outline?,
          tags: st.feature_tags ++ st.pending_tags,
          steps: [],
          examples: []
        }

        %{
          st
          | scenarios: [sc | st.scenarios],
            pending_tags: [],
            mode: :scenario,
            in_examples: false
        }

      String.starts_with?(trimmed, "Examples:") ->
        %{st | in_examples: true}

      String.starts_with?(trimmed, "|") ->
        cells = split_row(trimmed)

        if st.in_examples do
          [sc | rest] = st.scenarios
          %{st | scenarios: [%{sc | examples: sc.examples ++ [cells]} | rest]}
        else
          add_step_table_row(st, cells)
        end

      true ->
        case split_step(trimmed) do
          {kw, text} ->
            step = %{keyword: kw, text: text, line: line_no, doc: "", table: []}
            add_step(%{st | in_examples: false}, step)

          nil ->
            if st.mode == :feature do
              st
            else
              raise "#{st.path}:#{line_no}: unexpected line #{inspect(trimmed)}"
            end
        end
    end
  end

  defp strip_indent(raw, indent) do
    prefix = String.slice(raw, 0, indent)

    if String.length(raw) >= indent and String.trim(prefix) == "" do
      String.slice(raw, indent..-1//1)
    else
      String.trim_leading(raw)
    end
  end

  defp split_step(line) do
    Enum.find_value(["Given ", "When ", "Then ", "And ", "But "], fn kw ->
      if String.starts_with?(line, kw) do
        {String.trim(kw), String.trim(String.replace_prefix(line, kw, ""))}
      end
    end)
  end

  defp split_row(line) do
    line
    |> String.trim_leading("|")
    |> String.trim_trailing("|")
    |> String.split(~r/(?<!\\)\|/)
    |> Enum.map(fn cell ->
      cell |> String.trim() |> String.replace("\\|", "|")
    end)
  end

  defp add_step(%{mode: :background} = st, step), do: %{st | bg_steps: [step | st.bg_steps]}

  defp add_step(%{scenarios: [sc | rest]} = st, step) do
    %{st | scenarios: [%{sc | steps: [step | sc.steps]} | rest]}
  end

  defp put_step_doc(%{mode: :background, bg_steps: [h | t]} = st, doc) do
    %{st | bg_steps: [%{h | doc: doc} | t]}
  end

  defp put_step_doc(%{scenarios: [%{steps: [h | t]} = sc | rest]} = st, doc) do
    %{st | scenarios: [%{sc | steps: [%{h | doc: doc} | t]} | rest]}
  end

  defp add_step_table_row(%{mode: :background, bg_steps: [h | t]} = st, row) do
    %{st | bg_steps: [%{h | table: h.table ++ [row]} | t]}
  end

  defp add_step_table_row(%{scenarios: [%{steps: [h | t]} = sc | rest]} = st, row) do
    %{st | scenarios: [%{sc | steps: [%{h | table: h.table ++ [row]} | t]} | rest]}
  end

  defp expand_scenario(sc, bg_steps, feature, file) do
    steps = Enum.reverse(sc.steps)
    if steps == [], do: raise("#{file}:#{sc.line}: scenario #{sc.name} has no steps")

    unless Enum.any?(steps, &(&1.keyword == "Then")),
      do: raise("#{file}:#{sc.line}: scenario #{sc.name} has no Then step")

    if sc.outline? do
      [header | rows] = sc.examples

      rows
      |> Enum.with_index(1)
      |> Enum.map(fn {row, idx} ->
        subst = fn s ->
          header
          |> Enum.zip(row)
          |> Enum.reduce(s, fn {col, val}, acc -> String.replace(acc, "<#{col}>", val) end)
        end

        expanded =
          Enum.map(bg_steps ++ steps, fn s ->
            %{
              s
              | text: subst.(s.text),
                doc: subst.(s.doc),
                table: Enum.map(s.table, &Enum.map(&1, subst))
            }
          end)

        %{
          feature: feature,
          file: file,
          name: "#{subst.(sc.name)} ##{idx}",
          line: sc.line,
          tags: sc.tags,
          steps: expanded
        }
      end)
    else
      [
        %{
          feature: feature,
          file: file,
          name: sc.name,
          line: sc.line,
          tags: sc.tags,
          steps: bg_steps ++ steps
        }
      ]
    end
  end

  def load_requirements!(prose_dir) do
    prose_dir
    |> Path.join("*.md")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.reduce(%{}, fn file, acc ->
      text = File.read!(file)

      Regex.scan(~r/\*\*([A-Z]+-\d+) — ([^*]+?)\*\*/, text)
      |> Enum.reduce(acc, fn [_, id, title], map ->
        if Map.has_key?(map, id), do: raise("duplicate requirement #{id} in #{file}")
        Map.put(map, id, title)
      end)
    end)
  end

  def verify_coverage!(reqs, scenarios) do
    covered =
      Enum.reduce(scenarios, MapSet.new(), fn sc, acc ->
        req_tags =
          sc.tags
          |> Enum.flat_map(fn tag ->
            case Regex.run(~r/^@([A-Z]+-\d+)$/, tag) do
              [_, id] -> [id]
              _ -> []
            end
          end)

        if req_tags == [],
          do: raise("#{sc.file}:#{sc.line}: scenario #{sc.name} has no requirement tag")

        Enum.reduce(req_tags, acc, fn id, set ->
          unless Map.has_key?(reqs, id),
            do: raise("#{sc.file}:#{sc.line}: unknown requirement @#{id}")

          MapSet.put(set, id)
        end)
      end)

    missing = reqs |> Map.keys() |> Enum.reject(&MapSet.member?(covered, &1))
    if missing != [], do: raise("requirements without scenarios: #{Enum.join(missing, ", ")}")
  end
end

defmodule KogenCredo.LivingSpecTest do
  use ExUnit.Case, async: false

  alias KogenCredo.Diff.CLI, as: DiffCLI
  alias KogenCredo.Integrity
  alias KogenCredo.Integrity.ModuleRef
  alias KogenCredo.SpecGherkin
  alias KogenCredo.UnusedPublic

  @spec_dir __DIR__
  @repo_root Path.expand("..", __DIR__)

  defp bindings do
    [
      {~r/^Elixir source "([^"]+)":$/,
       fn w, [path], st ->
         Map.put(w, :files, [{path, st.doc <> "\n"}])
       end},
      {~r/^Elixir files:$/,
       fn w, [], st ->
         files =
           st.table
           |> tl()
           |> Enum.map(fn [p, src] -> {p, String.replace(src, "\\n", "\n") <> "\n"} end)

         Map.put(w, :files, files)
       end},
      {~r/^I run check "([^"]+)" with params (".*"|'.*')$/,
       fn w, [mod_name, raw_params], _st ->
         run_credo_check(w, mod_name, unquote_param(raw_params))
       end},
      {~r/^I run check "([^"]+)" across those files with params (".*"|'.*')$/,
       fn w, [mod_name, raw_params], _st ->
         run_credo_check(w, mod_name, unquote_param(raw_params))
       end},
      {~r/^reported lines are:$/,
       fn w, [], st ->
         want = st.table |> Enum.map(fn [l] -> String.to_integer(l) end) |> Enum.sort()
         got = w.issues |> Enum.map(& &1.line_no) |> Enum.sort()
         assert got == want, "issues: #{inspect(w.issues)}"
         w
       end},
      {~r/^reported files and lines are:$/,
       fn w, [], st ->
         want = st.table |> Enum.map(&hd/1) |> Enum.sort()
         got = w.issues |> Enum.map(&"#{&1.filename}:#{&1.line_no}") |> Enum.sort()
         assert got == want, "issues: #{inspect(w.issues)}"
         w
       end},
      {~r/^no issues are reported$/,
       fn w, [], _st ->
         assert w.issues == [], "unexpected issues: #{inspect(w.issues)}"
         w
       end},
      {~r/^I analyze source referencing a fresh uncompiled module name$/,
       fn w, [], _st ->
         unique = "KogenSpecUncompiled#{System.unique_integer([:positive])}"

         src = """
         defmodule Shop.StaticRef do
           alias #{unique}.Service
           def call, do: Service.run()
         end
         """

         sf = Credo.SourceFile.parse(src, "lib/shop/static_ref.ex")

         _ =
           Credo.Test.CheckRunner.run_check(
             [sf],
             KogenCredo.Check.Warning.DomainReach,
             domains: [[name: "shop", namespace: Shop, paths: ["lib/shop"]]]
           )

         Map.put(w, :fresh_module, "Elixir.#{unique}.Service")
       end},
      {~r/^no atom exists for that module name$/,
       fn w, [], _st ->
         assert_raise ArgumentError, fn -> String.to_existing_atom(w.fresh_module) end
         w
       end},
      {~r/^every check module under lib\/kogen_credo\/check is listed in docs\/checks\.md and \.credo\.example\.exs$/,
       fn w, [], _st ->
         checks_doc = File.read!(Path.join(@repo_root, "docs/checks.md"))
         example = File.read!(Path.join(@repo_root, ".credo.example.exs"))
         {:ok, %{configs: [%{checks: %{enabled: enabled}}]}} = Integrity.parse_config(example)
         enabled_map = Map.new(enabled, fn {%ModuleRef{name: name}, opts} -> {name, opts} end)

         modules =
           @repo_root
           |> Path.join("lib/kogen_credo/check/**/*.ex")
           |> Path.wildcard()
           |> Enum.sort()
           |> Enum.map(fn file ->
             case Regex.run(
                    ~r/defmodule (KogenCredo\.Check\.[A-Za-z0-9_.]+) do/,
                    File.read!(file)
                  ) do
               [_, mod] -> mod
               nil -> raise "missing defmodule in #{file}"
             end
           end)

         assert modules != []

         for mod <- modules do
           assert checks_doc =~ "| `#{mod}` |", "missing #{mod} in docs/checks.md"
           opts = Map.get(enabled_map, mod)

           assert is_list(opts) and Keyword.keyword?(opts),
                  "#{mod} not enabled with keyword params in .credo.example.exs: #{inspect(opts)}"
         end

         w
       end},
      {~r/^\.credo\.example\.exs enables DuplicateHelper and DuplicatedCode excluding test\/$/,
       fn w, [], _st ->
         example = File.read!(Path.join(@repo_root, ".credo.example.exs"))
         {:ok, %{configs: [%{checks: %{enabled: enabled}}]}} = Integrity.parse_config(example)
         enabled_map = Map.new(enabled, fn {%ModuleRef{name: name}, opts} -> {name, opts} end)
         dup_helper = Map.get(enabled_map, "KogenCredo.Check.Refactor.DuplicateHelper")
         assert is_list(dup_helper) and Keyword.keyword?(dup_helper)
         dup_code = Map.get(enabled_map, "Credo.Check.Design.DuplicatedCode")
         assert is_list(dup_code) and get_in(dup_code, [:files, :excluded]) == ["test/"]
         w
       end},
      {~r/^docs\/configuration\.md embeds \.credo\.example\.exs verbatim$/,
       fn w, [], _st ->
         example = File.read!(Path.join(@repo_root, ".credo.example.exs"))
         doc = File.read!(Path.join(@repo_root, "docs/configuration.md"))
         assert String.contains?(doc, example)
         w
       end},
      {~r/^I scan suppressions in source:$/,
       fn w, [], st ->
         Map.put(w, :suppression_result, Integrity.scan_suppressions(st.doc))
       end},
      {~r/^suppression kinds and lines are:$/,
       fn w, [], st ->
         {:ok, found} = w.suppression_result
         want = Enum.map(tl(st.table), fn [k, l] -> {String.to_atom(k), String.to_integer(l)} end)
         got = Enum.map(found, &{&1.kind, &1.line})
         assert got == want
         w
       end},
      {~r/^suppression scan returns an invalid_source error$/,
       fn w, [], _st ->
         assert {:error, {:invalid_source, _}} = w.suppression_result
         w
       end},
      {~r/^I parse Credo config containing an unknown module alias$/,
       fn w, [], _st ->
         unique = "KogenSpecUnknownConfig#{System.unique_integer([:positive])}"
         cfg = "%{configs: [%{name: \"default\", checks: [{#{unique}.Rule, []}]}]}"
         res = Integrity.parse_config(cfg)
         w |> Map.put(:parse_result, res) |> Map.put(:fresh_config_mod, "#{unique}.Rule")
       end},
      {~r/^parse_config succeeds with a ModuleRef and creates no atom for that module$/,
       fn w, [], _st ->
         assert {:ok, %{configs: [%{checks: [{%ModuleRef{name: name}, []}]}]}} = w.parse_result
         assert name == w.fresh_config_mod
         assert_raise ArgumentError, fn -> String.to_existing_atom("Elixir." <> name) end
         w
       end},
      {~r/^I parse Credo config:$/,
       fn w, [], st ->
         Map.put(w, :parse_result, Integrity.parse_config(st.doc))
       end},
      {~r/^parse_config returns an unsupported error$/,
       fn w, [], _st ->
         assert {:error, {:unsupported, _}} = w.parse_result
         w
       end},
      {~r/^I compare golden Credo config:$/,
       fn w, [], st ->
         Map.put(w, :golden_cfg, st.doc)
       end},
      {~r/^actual Credo config:$/,
       fn w, [], st ->
         Map.put(w, :compare_result, Integrity.compare_sources(w.golden_cfg, st.doc))
       end},
      {~r/^config differences include tags:$/,
       fn w, [], st ->
         {:ok, diffs} = w.compare_result
         tags = Enum.map(diffs, &elem(&1, 0))

         for [tag] <- st.table do
           assert String.to_atom(tag) in tags, "expected #{tag} in #{inspect(diffs)}"
         end

         w
       end},
      {~r/^config comparison returns an error$/,
       fn w, [], _st ->
         assert {:error, _} = w.compare_result
         w
       end},
      {~r/^a temp git repo whose base commit has "([^"]+)":$/,
       fn w, [rel], st ->
         dir =
           Path.join(System.tmp_dir!(), "kogen-credo-spec-#{System.unique_integer([:positive])}")

         File.mkdir_p!(dir)
         ExUnit.Callbacks.on_exit(fn -> File.rm_rf!(dir) end)
         git!(dir, ["init", "-q", "-b", "main"])
         full = Path.join(dir, rel)
         File.mkdir_p!(Path.dirname(full))
         File.write!(full, st.doc <> "\n")
         git_commit!(dir, "base")
         Map.put(w, :git_dir, dir)
       end},
      {~r/^head commit changes "([^"]+)" to:$/,
       fn w, [rel], st ->
         full = Path.join(w.git_dir, rel)
         File.mkdir_p!(Path.dirname(full))
         File.write!(full, st.doc <> "\n")
         git_commit!(w.git_dir, "head")
         w
       end},
      {~r/^I run diff CLI on the temp repo with args "([^"]+)"$/,
       fn w, [raw], _st ->
         argv = String.split(raw) ++ ["--repo", w.git_dir]
         {out, code} = DiffCLI.run(argv)
         Map.merge(w, %{diff_out: out, diff_code: code})
       end},
      {~r/^diff exit code is (\d+)$/,
       fn w, [code], _st ->
         assert w.diff_code == String.to_integer(code), "out: #{w.diff_out}"
         w
       end},
      {~r/^diff JSON output has finding rule "([^"]+)"$/,
       fn w, [rule], _st ->
         decoded = Jason.decode!(w.diff_out)
         rules = Enum.map(decoded["findings"], & &1["rule"])
         assert rule in rules, "findings: #{inspect(decoded)}"
         w
       end},
      {~r/^diff output contains "([^"]+)"$/,
       fn w, [needle], _st ->
         assert String.contains?(w.diff_out, needle), "out: #{w.diff_out}"
         w
       end},
      {~r/^I run UnusedPublic on compiled fixture modules$/,
       fn w, [], _st ->
         prev = Code.get_compiler_option(:debug_info)
         Code.put_compiler_option(:debug_info, true)

         id = System.unique_integer([:positive])
         mod_a = "KogenSpecUnusedA#{id}"
         mod_b = "KogenSpecUnusedB#{id}"
         mod_c = "KogenSpecNoDebug#{id}"

         src = """
         defmodule #{mod_a} do
           @behaviour GenServer
           def used, do: :ok
           def orphan, do: :ok
           def local_only, do: :ok
           def entry, do: local_only()
           @impl true
           def init(arg), do: {:ok, arg}
         end

         defmodule #{mod_b} do
           def run, do: #{mod_a}.used()
         end
         """

         {beams, _} =
           try do
             ExUnit.CaptureIO.with_io(:stderr, fn -> Code.compile_string(src) end)
           after
             Code.put_compiler_option(:debug_info, prev)
           end

         Code.put_compiler_option(:debug_info, false)

         {no_dbg, _} =
           try do
             ExUnit.CaptureIO.with_io(:stderr, fn ->
               Code.compile_string("defmodule #{mod_c} do\n  def f, do: :ok\nend\n")
             end)
           after
             Code.put_compiler_option(:debug_info, prev)
           end

         for {m, _} <- beams ++ no_dbg do
           :code.purge(m)
           :code.delete(m)
         end

         {infos, skipped} = UnusedPublic.collect(beams ++ no_dbg)
         findings = UnusedPublic.analyze(infos)
         mod_a_atom = Module.concat([mod_a])
         mod_c_atom = Module.concat([mod_c])
         a_findings = Enum.filter(findings, &(&1.module == mod_a_atom))

         Map.merge(w, %{
           unused_findings: a_findings,
           unused_skipped: skipped,
           unused_no_dbg_mod: mod_c_atom
         })
       end},
      {~r/^UnusedPublic findings include:$/,
       fn w, [], st ->
         got =
           Enum.map(
             w.unused_findings,
             &{Atom.to_string(&1.name), &1.arity, Atom.to_string(&1.kind)}
           )

         for [name, arity, kind] <- tl(st.table) do
           assert {name, String.to_integer(arity), kind} in got, "got: #{inspect(got)}"
         end

         w
       end},
      {~r/^UnusedPublic findings exclude "([^"]+)" and "([^"]+)"$/,
       fn w, [n1, n2], _st ->
         names = Enum.map(w.unused_findings, &Atom.to_string(&1.name))
         refute n1 in names
         refute n2 in names
         w
       end},
      {~r/^UnusedPublic surfaces a beam without debug info in skipped$/,
       fn w, [], _st ->
         assert Enum.any?(w.unused_skipped, fn {mod, reason} ->
                  mod == w.unused_no_dbg_mod and reason == :no_debug_info
                end)

         w
       end}
    ]
  end

  defp unquote_param(raw) do
    String.slice(raw, 1, String.length(raw) - 2)
  end

  defp run_credo_check(w, mod_name, params_text) do
    check = Module.concat(String.split(mod_name, "."))
    {:module, ^check} = Code.ensure_loaded(check)
    {params, _} = Code.eval_string("[" <> params_text <> "]")

    source_files =
      for {path, src} <- w.files do
        sf = Credo.SourceFile.parse(src, path)
        assert sf.status == :valid
        sf
      end

    issues = Credo.Test.CheckRunner.run_check(source_files, check, params)
    Map.put(w, :issues, issues)
  end

  @git_env [{"GIT_DIR", nil}, {"GIT_WORK_TREE", nil}, {"GIT_INDEX_FILE", nil}]

  defp git!(dir, args) do
    {out, code} = System.cmd("git", ["-C", dir | args], stderr_to_stdout: true, env: @git_env)
    assert code == 0, "git #{Enum.join(args, " ")} failed: #{out}"
  end

  defp git_commit!(dir, message) do
    git!(dir, ["add", "-A"])

    git!(dir, [
      "-c",
      "user.name=Spec",
      "-c",
      "user.email=spec@example.test",
      "-c",
      "commit.gpgsign=false",
      "-c",
      "core.hooksPath=/dev/null",
      "commit",
      "-q",
      "-m",
      message
    ])
  end

  @reqs SpecGherkin.load_requirements!(Path.join(@spec_dir, "prose"))
  @feature_paths @spec_dir |> Path.join("features/*.feature") |> Path.wildcard() |> Enum.sort()
  @scenarios Enum.flat_map(@feature_paths, &SpecGherkin.parse_file!/1)

  if @feature_paths == [] or @scenarios == [] do
    raise "no spec features or scenarios found"
  end

  test "spec prose requirements and step bindings are complete and unambiguous" do
    SpecGherkin.verify_coverage!(@reqs, @scenarios)
    defs = Enum.with_index(bindings())

    used =
      for sc <- @scenarios, st <- sc.steps, reduce: MapSet.new() do
        acc ->
          matches = Enum.filter(defs, fn {{re, _}, _} -> Regex.match?(re, st.text) end)

          assert length(matches) == 1,
                 "#{sc.file}:#{st.line}: step #{inspect(st.text)} matched #{length(matches)} bindings"

          [{_, idx}] = matches
          MapSet.put(acc, idx)
      end

    for {{re, _}, idx} <- defs do
      assert MapSet.member?(used, idx), "unused step binding #{inspect(re)}"
    end
  end

  for sc <- @scenarios do
    @sc sc
    test "#{sc.file}: #{sc.name}" do
      defs = bindings()

      Enum.reduce(@sc.steps, %{}, fn st, acc ->
        {re, fun} = Enum.find(defs, fn {re, _} -> Regex.match?(re, st.text) end)
        [_ | captures] = Regex.run(re, st.text)
        fun.(acc, captures, st)
      end)
    end
  end
end
