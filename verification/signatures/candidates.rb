# frozen_string_literal: true

require "digest"
require "json"
require "rbs"
require_relative "../application/portable_library_surface"

# A candidate is one method type that sigfactory did not make: a line of a
# gem's own signature files, of an RBS collection, or of a file a person
# wrote. It is a hint, never a premise. This reads the candidates of the
# files a run names, holds each one to what a conformance saw on the app's gems
# (candidate_conformance.rb), and writes into the generated signatures only the
# ones that held. Every candidate leaves a record: `observed`, or `dropped`
# with the reason. A candidate that does not hold is dropped as it is. It
# is never made wider to fit, because the wider type would be sigfactory's
# guess and not the candidate.
#
# The first form it knows is an instance method with no parameters that
# returns an instance of one class, or that or nil. Any other form is
# dropped as unsupported, so the untyped declaration stays.
#
#   ruby verification/signatures/candidates.rb plan FILE_OR_FOLDER... > candidate_plan.json
module Candidates
  PLAN = "candidate_plan.json"
  OBSERVATIONS = "candidate_observations.json"

  # Ruby runs any method with a block, so the written type takes one too.
  BLOCK = "?{ (*untyped, **untyped) -> untyped }"

  ASSUMPTIONS = [
    "the conformance loads the frameworks and not the app: a definition a gem or the app puts in front of the method at boot is not seen",
    "an observed type speaks for the calls the conformance made, on receivers it made itself: it is the grade of a conformance alone",
    "a class that the app's own code defines answers with its own declarations, which stay as they are"
  ].freeze

  # The candidates of one signature text, in the order written. Each has
  # the namespaces it was written in, innermost first, since RBS looks a
  # relative name up through them.
  def self.read(text, source)
    walk(RBS::Parser.parse_signature(text).last, []).map { _1.merge(source: source) }
  end

  def self.walk(decls, nesting)
    decls.flat_map do |decl|
      next [] unless decl.is_a?(RBS::AST::Declarations::Class) || decl.is_a?(RBS::AST::Declarations::Module)
      name = decl.name.to_s
      owner = name.start_with?("::") || nesting.empty? ? name.delete_prefix("::") : "#{nesting.first}::#{name}"
      inner = [owner] + nesting
      decl.members.grep(RBS::AST::Members::MethodDefinition).map { candidate(inner, _1) } + walk(decl.members, inner)
    end
  end

  def self.candidate(nesting, member)
    type = member.overloads.map { _1.method_type.to_s }
    type << "..." if member.overloading?
    row = { owner: nesting.first, nesting: nesting, kind: member.kind.to_s, name: member.name.to_s, type: type.join(" | ") }
    reason = unsupported(member) and return row.merge(unsupported: reason)
    result = member.overloads.first.method_type.type.return_type
    optional = result.is_a?(RBS::Types::Optional)
    result = result.type if optional
    row.merge(returns: result.name.to_s, optional: optional)
  end

  # Why the check does not know this form, or nil when it does.
  def self.unsupported(member)
    return "it is not an instance method" unless member.kind == :instance
    return "it has more than one overload" if member.overloading? || member.overloads.size != 1
    type = member.overloads.first.method_type
    return "it has type parameters" unless type.type_params.empty?
    return "it takes a block" if type.block
    function = type.type
    return "it does not list its parameters" unless function.is_a?(RBS::Types::Function)
    lists = [function.required_positionals, function.optional_positionals, function.trailing_positionals,
             function.required_keywords, function.optional_keywords]
    return "it takes parameters" unless lists.all?(&:empty?) && !function.rest_positionals && !function.rest_keywords
    result = function.return_type
    result = result.type if result.is_a?(RBS::Types::Optional)
    return "its return type is not one class" unless result.is_a?(RBS::Types::ClassInstance) && result.args.empty?
    nil
  end

  # The plan a conformance reads: every candidate of the named files, and each
  # file with its digest, so a record says which text it came from. A file
  # that does not parse gives no candidate and does not stop the others.
  def self.plan(paths)
    sources = []
    candidates = paths.flat_map do |path|
      files = File.directory?(path) ? Dir.glob("**/*.rbs", base: path).sort.map { [_1, File.join(path, _1)] } : [[File.basename(path), path]]
      files.flat_map do |label, file|
        text = File.read(file, encoding: "UTF-8")
        source = { path: label, sha256: Digest::SHA256.hexdigest(text) }
        sources << source
        begin
          read(text, label)
        rescue RBS::ParsingError => error
          source[:unreadable] = error.class.name
          []
        end
      end
    end
    # Two declarations of one method are two claims, and no rule says which
    # one the files mean.
    twice = candidates.group_by { _1.values_at(:owner, :kind, :name) }.select { |_, rows| rows.size > 1 }.keys
    candidates = candidates.each_with_index.map do |row, id|
      row = row.except(:returns, :optional).merge(unsupported: "the files declare it more than once") if twice.include?(row.values_at(:owner, :kind, :name)) && !row[:unsupported]
      { id: id }.merge(row)
    end
    { sources: sources, candidates: candidates }
  end

  # One record a candidate: what the conformance saw of it, and whether it held.
  def self.judge(candidates, observations)
    seen = observations.to_h { [_1.fetch("id"), _1] }
    candidates.map do |candidate|
      record = candidate.slice("id", "owner", "name", "source").merge("candidate" => candidate.fetch("type"))
      observation = seen[candidate.fetch("id")]
      result, detail = verdict(candidate, observation)
      record.merge!("result" => result == "observed" ? "observed" : "dropped")
      record.merge!("reason" => result, "detail" => detail) unless result == "observed"
      next record unless observation
      record.merge!(observation.slice("defined_in", "receiver", "calls", "classes"))
      next record unless result == "observed"
      record.merge("type" => "() #{BLOCK} -> ::#{observation.fetch("returns")}#{"?" if candidate.fetch("optional")}",
                   "returns" => observation.fetch("returns"))
    end
  end

  def self.verdict(candidate, observation)
    return ["unsupported", candidate.fetch("unsupported")] if candidate["unsupported"]
    return ["unreached", "the conformance did not answer for it"] unless observation
    return ["unreached", observation.fetch("unreached")] if observation["unreached"]
    return ["shape", "the method is #{observation.fetch("visibility")}"] unless observation.fetch("visibility") == "public"
    parameters = observation.fetch("parameters")
    return ["shape", "the method takes #{parameters.map { _1.join(" ") }.join(", ")}"] unless parameters.empty?
    classes = observation.fetch("classes")
    return ["unreached", "the conformance made no call"] if classes.empty?
    misfit = observation.fetch("misfits").reject { _1 == "NilClass" && candidate.fetch("optional") }
    return ["contradicted", "a call returned #{misfit.first}"] unless misfit.empty?
    ["observed", nil]
  end

  # The digest of each body of a method that the conformance ran, from the
  # closure its run evidence left (dependencies/run_evidence.rb): a line is
  # the gem, the file, `Owner#name@index`, and the digest. So an observed
  # record names the code it was observed on, not a version.
  def self.bodies(closure)
    return {} unless File.file?(closure)
    File.readlines(closure, chomp: true).each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |line, found|
      method, digest = line.split(" ").last(2)
      found[method.sub(/@\d+\z/, "")] << digest if method&.include?("#")
    end
  end

  # The names that RBS core and these standard libraries declare. A class
  # one of them declares is not declared again here.
  def self.shipped(libraries)
    loader = RBS::EnvironmentLoader.new
    libraries.each { loader.add(library: _1) }
    environment = RBS::Environment.from_loader(loader)
    environment.class_decls.keys.to_set { _1.to_s.delete_prefix("::") }
  end

  # Adds the candidates that held to the signature. A candidate goes on
  # each class the conformance named as answering with the method's definition,
  # where the signature declares that class: in place of the untyped
  # declaration of the method there, or as a new one where the class
  # declares none. A method a contract already types keeps the contract's
  # type. A class below that answers with another definition keeps the
  # method untyped. The return class is declared, untyped in every method,
  # where nothing declares it.
  def self.render(signature, output, libraries = [])
    paths = [PLAN, OBSERVATIONS].map { File.join(output, _1) }
    return [signature, { unresolved: "no candidates named" }] unless paths.all? { File.file?(_1) }
    plan, observation = paths.map { JSON.parse(File.read(_1)) }
    return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    observations = observation.fetch("candidates")
    records = judge(plan.fetch("candidates"), observations)
    bodies = bodies(File.join(output, "evidence", "candidate_conformance.closure"))
    records.each { |record| record["bodies"] = bodies.fetch("#{record["defined_in"]}##{record["name"]}", []) if record["result"] == "observed" }
    text, surfaces = place(signature, records, observations.to_h { [_1.fetch("id"), _1] })
    decls = PortableLibrarySurface.flatten(RBS::Parser.parse_signature(text).last)
    shipped = shipped(libraries)
    declared = decls.to_set { _1.name.to_s.delete_prefix("::") } | shipped
    returned = records.filter_map { _1["returns"] if _1["written"]&.any? }.uniq
    # The return class takes each method a closed declaration of it leaves
    # out; an outer name is declared only where nothing declares it.
    wanted = surfaces.select { |name, _| returned.include?(name) ? !shipped.include?(name) : !declared.include?(name) }
    counts = {}
    text += PortableLibrarySurface.referenced(decls, wanted, counts)
    RBS::Parser.parse_signature(text)
    [text, { sources: plan.fetch("sources"), records: records, declared: counts, versions: observation["versions"],
             summary: records.map { _1["result"] == "observed" ? "observed" : _1.fetch("reason") }.tally.sort.to_h,
             written: records.sum { _1.fetch("written", []).size }, assumptions: ASSUMPTIONS }]
  end

  def self.place(signature, records, observations)
    top = RBS::Parser.parse_signature(signature).last
    decls = PortableLibrarySurface.flatten(top)
    classes = decls.grep(RBS::AST::Declarations::Class).group_by { _1.name.to_s.delete_prefix("::") }
    untyped = RBS::Parser.parse_method_type(PortableApplication::UNTYPED).to_s
    edits = []
    added = +""
    surfaces = {}
    records.each do |record|
      next unless record["result"] == "observed"
      observation = observations.fetch(record.fetch("id"))
      name = record.fetch("name")
      own = ->(host) { classes.fetch(host, []).flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :instance && _1.name.to_s == name } }
      record["written"] = []
      record["kept"] = {}
      observation.fetch("hosts").each do |host|
        next record["kept"][host] = "no signature declares the class" unless classes.key?(host)
        defs = own.(host)
        if defs.empty?
          next record["kept"][host] = "an ancestor's declaration answers it" if PortableLibrarySurface.answered(decls, "::#{host}").fetch(:instance, []).include?(name)
          added << "class ::#{host}\n  def #{name}: #{record.fetch("type")}\nend\n"
        elsif defs.one? && defs.first.overloads.one? && !defs.first.overloading? && defs.first.overloads.first.method_type.to_s == untyped
          edits << [defs.first.location, "def #{name}: #{record.fetch("type")}"]
        else
          next record["kept"][host] = "the signatures already type it"
        end
        record["written"] << host
      end
      next if record["written"].empty?
      # A class below a host that answers with another definition must not
      # take the host's type by inheritance.
      observation.fetch("overriders").each do |klass|
        added << "class ::#{klass}\n  def #{name}: #{PortableApplication::UNTYPED}\nend\n" if classes.key?(klass) && own.(klass).empty?
      end
      surfaces.merge!(observation.fetch("surfaces"))
    end
    text = signature.dup
    edits.sort_by { -_1.first.start_pos }.each do |location, replacement|
      range = location.start_pos...location.end_pos
      raise "A declaration moved: #{text[range]}" unless text[range].start_with?("def ")
      text[range] = replacement
    end
    [text + added, surfaces]
  end
end

puts JSON.pretty_generate(Candidates.plan(ARGV.drop(1))) if $PROGRAM_NAME == __FILE__ && ARGV.first == "plan"
