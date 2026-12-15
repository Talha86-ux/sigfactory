# frozen_string_literal: true
# rbs_inline: enabled

require "json"
require_relative "tree_digest"

module Sigfactory
  # The contracts sigfactory ships: types of a library's own methods that
  # were checked where sigfactory is built, each with the methods of the
  # library it stands on and the bodies those methods had when it was
  # checked. In an app, a contract stands while every one of those methods
  # is the one Ruby runs and has one of those bodies; otherwise the
  # methods it types stay untyped, and the first premise that does not hold says
  # why.
  #
  # A contract is not keyed on a gem version: two releases with the same
  # bodies are the same to it, and a release with another body is not
  # covered until someone checked that body.
  #
  # Pure: contracts and the booted app's answers in, what stands out. It
  # knows nothing of Rails, files of a gem, or how a body was checked.
  module Contracts
    # The layout of the shipped file. A change an older sigfactory cannot
    # read raises it.
    FORMAT = 1 #: Integer

    FILE = File.expand_path("contracts.json", File.dirname(__FILE__)) #: String

    # The text is not a list of contracts this sigfactory can read.
    class Invalid < StandardError; end

    # A method of a library that a contract stands on: key names its def
    # in the file, as Bodies does, and bodies are the digests of the bodies
    # that were checked.
    Premise = Data.define(
      :gem, #: String
      :path, #: String
      :key, #: String
      :bodies #: Array[String]
    )

    # A method the contract types: type is an RBS method type.
    Member = Data.define(
      :owner, #: String
      :name, #: String
      :type #: String
    )

    Contract = Data.define(
      :name, #: String
      :premises, #: Array[Premise]
      :typed #: Array[Member]
    )

    # The methods of one file of a gem that the booted app is asked about.
    Asked = Data.define(
      :gem, #: String
      :path, #: String
      :keys #: Array[String]
    )

    # A premise that does not hold in an app. state is the answer's, or
    # "unanswered" when the facts hold no answer for the method, or
    # "changed" when the method is the one Ruby runs with a body that
    # nobody checked.
    Broken = Data.define(
      :premise, #: Premise
      :state, #: String
      :detail #: String?
    )

    # A contract in an app, with the premises that do not hold there.
    Standing = Data.define(
      :contract, #: Contract
      :broken #: Array[Broken]
    )

    class Standing
      #: () -> bool
      def stands? = broken.empty?
    end

    # @rbs!
    #   self.@shipped: Array[Contract]?

    # The contracts this sigfactory ships; none until the file is there.
    #: () -> Array[Contract]
    def self.shipped
      @shipped ||= File.file?(FILE) ? read(File.read(FILE, encoding: "UTF-8")) : []
    end

    # What the booted app is asked: each method the contracts stand on,
    # once, by the file it is in.
    # @rbs contracts: Array[Contract]
    #: (Array[Contract]) -> Array[Asked]
    def self.asked(contracts)
      contracts.flat_map(&:premises).group_by { [_1.gem, _1.path] }.sort.map do |_, premises|
        first = premises.fetch(0)
        Asked.new(gem: first.gem, path: first.path, keys: premises.map(&:key).uniq.sort)
      end
    end

    # Whether the answers leave out a method the contracts stand on, so
    # the app has to be asked again. bodies is nil for facts that were
    # asked about none.
    # @rbs contracts: Array[Contract]
    # @rbs bodies: Array[Facts::Body]?
    #: (Array[Contract], Array[Facts::Body]?) -> bool
    def self.unanswered?(contracts, bodies)
      answered = (bodies || []).to_set { [_1.gem, _1.path, _1.key] }
      contracts.flat_map(&:premises).any? { !answered.include?([_1.gem, _1.path, _1.key]) }
    end

    # Each contract with the premises that do not hold in the app that
    # gave these answers.
    # @rbs contracts: Array[Contract]
    # @rbs bodies: Array[Facts::Body]?
    #: (Array[Contract], Array[Facts::Body]?) -> Array[Standing]
    def self.standing(contracts, bodies)
      answers = (bodies || []).to_h { [[_1.gem, _1.path, _1.key], _1] }
      contracts.map do |contract|
        broken = contract.premises.filter_map { broken(_1, answers.fetch([_1.gem, _1.path, _1.key], nil)) }
        Standing.new(contract: contract, broken: broken)
      end
    end

    # Why a premise does not hold by the app's answer for its method, nil
    # when it holds.
    # @rbs premise: Premise
    # @rbs answer: Facts::Body?
    #: (Premise, Facts::Body?) -> Broken?
    def self.broken(premise, answer)
      return Broken.new(premise: premise, state: "unanswered", detail: nil) unless answer
      return Broken.new(premise: premise, state: answer.state, detail: answer.detail) unless answer.state == "active"

      digest = answer.digest
      Broken.new(premise: premise, state: "changed", detail: digest) unless digest && premise.bodies.include?(digest)
    end

    # The contracts as the shipped file holds them, with the form the
    # digests were written in.
    # @rbs contracts: Array[Contract]
    #: (Array[Contract]) -> String
    def self.dump(contracts)
      rows = contracts.sort_by(&:name).map do |contract|
        { name: contract.name, premises: contract.premises.map(&:to_h), typed: contract.typed.map(&:to_h) }
      end
      "#{JSON.pretty_generate({ sigfactory_contracts: FORMAT, digests: TreeDigest.form_name, contracts: rows })}\n"
    end

    # Raises Invalid for a text that is not what dump writes, or whose
    # digests another form of the digest wrote: those would match no body.
    # @rbs text: String
    #: (String) -> Array[Contract]
    def self.read(text)
      value = JSON.parse(text)
      top = hash(value, "contracts")
      format = top["sigfactory_contracts"]
      raise Invalid, "contracts.sigfactory_contracts: format #{format.inspect}, but this sigfactory reads format #{FORMAT}" unless format == FORMAT
      form = top["digests"]
      raise Invalid, "contracts.digests: #{form.inspect}, but this sigfactory writes #{TreeDigest.form_name}" unless form == TreeDigest.form_name

      list(top["contracts"], "contracts.contracts").each_with_index.map do |row, index|
        at = "contracts.contracts[#{index}]"
        contract = hash(row, at)
        Contract.new(
          name: string(contract["name"], "#{at}.name"),
          premises: list(contract["premises"], "#{at}.premises").each_with_index.map do |found, place|
            premise = hash(found, "#{at}.premises[#{place}]")
            Premise.new(gem: string(premise["gem"], "#{at}.premises[#{place}].gem"), path: string(premise["path"], "#{at}.premises[#{place}].path"),
                        key: string(premise["key"], "#{at}.premises[#{place}].key"),
                        bodies: list(premise["bodies"], "#{at}.premises[#{place}].bodies").map { string(_1, "#{at}.premises[#{place}].bodies") })
          end,
          typed: list(contract["typed"], "#{at}.typed").each_with_index.map do |found, place|
            member = hash(found, "#{at}.typed[#{place}]")
            Member.new(owner: string(member["owner"], "#{at}.typed[#{place}].owner"), name: string(member["name"], "#{at}.typed[#{place}].name"),
                       type: string(member["type"], "#{at}.typed[#{place}].type"))
          end
        )
      end
    rescue JSON::ParserError => e
      raise Invalid, "contracts: not JSON (#{e.message})"
    end

    # @rbs value: untyped
    # @rbs at: String
    #: (untyped, String) -> Hash[String, untyped]
    def self.hash(value, at) = value.is_a?(Hash) ? value : raise(Invalid, "#{at}: expected object, got #{value.inspect}")

    # @rbs value: untyped
    # @rbs at: String
    #: (untyped, String) -> Array[untyped]
    def self.list(value, at) = value.is_a?(Array) ? value : raise(Invalid, "#{at}: expected array, got #{value.inspect}")

    # @rbs value: untyped
    # @rbs at: String
    #: (untyped, String) -> String
    def self.string(value, at) = value.is_a?(String) ? value : raise(Invalid, "#{at}: expected string, got #{value.inspect}")
  end
end
