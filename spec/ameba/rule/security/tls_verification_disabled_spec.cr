require "../../../spec_helper"

module Ameba::Rule::Security
  describe TlsVerificationDisabled do
    high = TlsVerificationDisabled::MSG_UNCONDITIONAL
    soft = TlsVerificationDisabled::MSG_CONDITIONAL
    passed_on = TlsVerificationDisabled::MSG_PASSED_ON
    subject = TlsVerificationDisabled.new

    medium = TlsVerificationDisabled.new
    medium.min_confidence = :medium

    low = TlsVerificationDisabled.new
    low.min_confidence = :low

    lenient = TlsVerificationDisabled.new
    lenient.opt_in_name_pattern = "lenient"

    describe "unconditional shapes" do
      it "flags an assignment of VerifyMode::NONE" do
        expect_issue subject, <<-CRYSTAL, msg: high
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags an assignment on a nested receiver" do
        expect_issue subject, <<-CRYSTAL, msg: high
          client.tls.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags a global path" do
        expect_issue subject, <<-CRYSTAL, msg: high
          context.verify_mode = ::OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags the insecure client context" do
        expect_issue subject, <<-CRYSTAL, msg: high
          x = HTTP::Client.new(host, tls: OpenSSL::SSL::Context::Client.insecure)
                                        # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags a client context built from a hash with no verification" do
        expect_issue subject, <<-CRYSTAL, msg: high
          x = OpenSSL::SSL::Context::Client.from_hash({"key" => "a.key", "cert" => "a.crt", "verify_mode" => "none"})
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags a client context built from a named tuple with no verification" do
        expect_issue subject, <<-CRYSTAL, msg: high
          x = OpenSSL::SSL::Context::Client.from_hash({key: "a.key", cert: "a.crt", verify_mode: "none"})
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "allows a client context built from a hash that verifies" do
        expect_no_issues low, <<-CRYSTAL
          a = OpenSSL::SSL::Context::Client.from_hash({"key" => "a.key", "cert" => "a.crt", "verify_mode" => "peer"})
          b = OpenSSL::SSL::Context::Client.from_hash({"key" => "a.key", "cert" => "a.crt"})
          c = OpenSSL::SSL::Context::Server.from_hash({"key" => "a.key", "cert" => "a.crt", "verify_mode" => "none"})
          CRYSTAL
      end

      it "flags an unconditional assignment inside a method" do
        expect_issue subject, <<-CRYSTAL, msg: high
          def connect(context)
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "flags an assignment inside a block" do
        expect_issue subject, <<-CRYSTAL, msg: high
          clients.each do |client|
            client.tls.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end
    end

    describe "methods with an opt-in name" do
      it "reports the code of such a method one level lower" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          def insecure_context
            context = OpenSSL::SSL::Context::Client.new
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            context
          end
          CRYSTAL
        expect_no_issues subject, <<-CRYSTAL
          def skip_verification(client)
            client.tls.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          end
          CRYSTAL
      end

      it "keeps the full level for a method with another name" do
        expect_issue subject, <<-CRYSTAL, msg: high
          def build_context
            OpenSSL::SSL::Context::Client.insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "uses the configured name pattern" do
        expect_issue lenient, <<-CRYSTAL, msg: high
          def insecure_context
            OpenSSL::SSL::Context::Client.insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
        expect_no_issues lenient, <<-CRYSTAL
          def lenient_context
            OpenSSL::SSL::Context::Client.insecure
          end
          CRYSTAL
      end
    end

    describe "values that travel" do
      it "follows a local variable" do
        expect_issue subject, <<-CRYSTAL, msg: high
          mode = OpenSSL::SSL::VerifyMode::NONE
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "follows a constant of the file" do
        expect_issue subject, <<-CRYSTAL, msg: high
          LAX = OpenSSL::SSL::VerifyMode::NONE
          context.verify_mode = LAX
          # ^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "follows an alias of the file" do
        expect_issue subject, <<-CRYSTAL, msg: high
          alias Mode = OpenSSL::SSL::VerifyMode
          context.verify_mode = Mode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a branch of a ternary at medium confidence" do
        expect_no_issues subject, <<-CRYSTAL
          context.verify_mode = lax ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          CRYSTAL
        expect_issue medium, <<-CRYSTAL, msg: soft
          context.verify_mode = lax ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "keeps the report when the value is replaced later" do
        expect_issue subject, <<-CRYSTAL, msg: high
          mode = OpenSSL::SSL::VerifyMode::NONE
          mode = OpenSSL::SSL::VerifyMode::PEER
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "allows a variable that holds a verifying mode" do
        expect_no_issues low, <<-CRYSTAL
          mode = OpenSSL::SSL::VerifyMode::PEER
          context.verify_mode = mode
          CRYSTAL
      end
    end

    describe "other uses of the NONE constant" do
      it "reports an argument of an unknown method at medium confidence" do
        expect_no_issues subject, <<-CRYSTAL
          x = Connection.new(host, OpenSSL::SSL::VerifyMode::NONE)
          CRYSTAL
        expect_issue medium, <<-CRYSTAL, msg: passed_on
          x = Connection.new(host, OpenSSL::SSL::VerifyMode::NONE)
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a named argument that is not documented at medium confidence" do
        expect_issue medium, <<-CRYSTAL, msg: passed_on
          x = Connection.new(host, verify_mode: OpenSSL::SSL::VerifyMode::NONE)
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a hash value at medium confidence" do
        expect_issue medium, <<-CRYSTAL, msg: passed_on
          x = Connection.new(host, {"verify_mode" => OpenSSL::SSL::VerifyMode::NONE})
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports the use under a condition at low confidence" do
        expect_no_issues medium, <<-CRYSTAL
          if insecure
            x = Connection.new(host, OpenSSL::SSL::VerifyMode::NONE)
          end
          CRYSTAL
        expect_issue low, <<-CRYSTAL, msg: passed_on
          if insecure
            x = Connection.new(host, OpenSSL::SSL::VerifyMode::NONE)
              # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "allows a comparison with the constant" do
        expect_no_issues low, <<-CRYSTAL
          a = context.verify_mode == OpenSSL::SSL::VerifyMode::NONE
          b = context.verify_mode != OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "allows a constant of another type with the same last names" do
        expect_no_issues low, <<-CRYSTAL
          a = Connection.new(host, Other::SSL::VerifyMode::NONE)
          context.verify_mode = Other::SSL::VerifyMode::NONE
          CRYSTAL
      end
    end

    describe "conditional shapes" do
      it "hides conditional sites by default" do
        expect_no_issues subject, <<-CRYSTAL
          if options.insecure?
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          end
          CRYSTAL
      end

      it "flags a site behind an if at medium" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          if options.insecure?
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "flags a site behind an unless at medium" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          unless verify
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "flags a site behind a case at medium" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          case mode
          when "off"
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "flags a modifier condition at medium" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          x = 1
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE if skip_verify
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags a site behind a boolean operator at medium" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          skip_verify && context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
                       # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "flags a conditional insecure context at medium" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          tls = OpenSSL::SSL::Context::Client.insecure if insecure
              # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reads code after a guard clause as conditional" do
        expect_no_issues subject, <<-CRYSTAL
          def tls_context(verify : Bool)
            return OpenSSL::SSL::Context::Client.new if verify

            context = OpenSSL::SSL::Context::Client.new
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            context
          end
          CRYSTAL
        expect_issue medium, <<-CRYSTAL, msg: soft
          def tls_context
            return true unless @insecure

            OpenSSL::SSL::Context::Client.insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "keeps the full level before a guard clause and after a check that raises" do
        expect_issue subject, <<-CRYSTAL, msg: high
          def tls_context(host)
            context = OpenSSL::SSL::Context::Client.new
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            return context if host.empty?

            context
          end

          def other(host)
            raise ArgumentError.new("no host") if host.empty?

            context = OpenSSL::SSL::Context::Client.new
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "gives the same level to a test environment condition" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          if ENV["APP_ENV"] == "test"
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "gives the same level when the other arm verifies" do
        expect_issue medium, <<-CRYSTAL, msg: soft
          if insecure
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          else
            context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          end
          CRYSTAL
      end
    end

    describe "server contexts" do
      it "allows a receiver built from a server context" do
        expect_no_issues low, <<-CRYSTAL
          context = OpenSSL::SSL::Context::Server.new
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "allows a method that returns a server context" do
        expect_no_issues low, <<-CRYSTAL
          def build(config) : OpenSSL::SSL::Context::Server
            context = config.context
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            context
          end
          CRYSTAL
      end

      it "allows an insecure context that gets another verify mode in the same method" do
        expect_no_issues low, <<-CRYSTAL
          def pinned_client(ca : String)
            context = OpenSSL::SSL::Context::Client.insecure
            context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
            context.ca_certificates = ca
            context
          end
          CRYSTAL
      end

      it "flags an insecure context when the mode is set on another context or to NONE" do
        expect_issue subject, <<-CRYSTAL, msg: high
          def client(other)
            context = OpenSSL::SSL::Context::Client.insecure
                    # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            other.verify_mode = OpenSSL::SSL::VerifyMode::PEER
            context
          end

          def plain
            context = OpenSSL::SSL::Context::Client.insecure
                    # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            context
          end
          CRYSTAL
      end

      it "allows the insecure server context" do
        expect_no_issues low, <<-CRYSTAL
          x = OpenSSL::SSL::Context::Server.insecure
          CRYSTAL
      end

      it "does not take a server type of another namespace" do
        expect_issue subject, <<-CRYSTAL, msg: high
          context = Other::Context::Server.new
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "still flags a client context" do
        expect_issue subject, <<-CRYSTAL, msg: high
          context = OpenSSL::SSL::Context::Client.new
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end
    end

    describe "safe code" do
      it "allows verifying modes" do
        expect_no_issues low, <<-CRYSTAL
          context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          x = Connection.new(host, verify_mode: OpenSSL::SSL::VerifyMode::PEER)
          CRYSTAL
      end

      it "allows a client context with a CA file" do
        expect_no_issues low, <<-CRYSTAL
          context = OpenSSL::SSL::Context::Client.new
          context.ca_certificates = "ca.pem"
          CRYSTAL
      end

      it "allows the insecure call of another type" do
        expect_no_issues low, <<-CRYSTAL
          x = Other::Context::Client.insecure
          CRYSTAL
      end

      it "skips spec files" do
        expect_no_issues subject, <<-CRYSTAL, path: "src/client_spec.cr"
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "skips macro code" do
        expect_no_issues subject, <<-CRYSTAL
          macro disable(context)
            {{context}}.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          end
          CRYSTAL
      end
    end
  end
end
