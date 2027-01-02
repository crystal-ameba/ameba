require "../../../spec_helper"

module Ameba::Rule::Security
  describe TlsVerificationDisabled do
    subject = TlsVerificationDisabled.new

    medium_rule = TlsVerificationDisabled.new
    medium_rule.min_confidence = :medium

    low_rule = TlsVerificationDisabled.new
    low_rule.min_confidence = :low

    msg_unconditional = TlsVerificationDisabled::MSG_UNCONDITIONAL
    msg_conditional = TlsVerificationDisabled::MSG_CONDITIONAL

    context "verify mode" do
      it "reports if `NONE` is assigned" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports if `NONE` is given by its global path" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context.verify_mode = ::OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports if `NONE` is spelled otherwise" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context.verify_mode = OpenSSL::SSL::VerifyMode::None
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = LibSSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = LibSSL::VerifyMode::None
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = :none
          # ^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = (OpenSSL::SSL::VerifyMode::NONE)
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports within a method" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          def connect(context)
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "reports within a block" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          clients.each do |client|
            client.tls.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "passes if another mode is assigned" do
        expect_no_issues low_rule, <<-CRYSTAL
          context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          context.verify_mode = :peer
          CRYSTAL
      end

      it "passes if `NONE` belongs to another type" do
        expect_no_issues low_rule, <<-CRYSTAL
          context.verify_mode = Other::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "passes in the spec files" do
        expect_no_issues low_rule, <<-CRYSTAL, path: "source_spec.cr"
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "passes in the macro code" do
        expect_no_issues low_rule, <<-CRYSTAL
          macro disable(context)
            {{ context }}.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          end
          CRYSTAL
      end
    end

    context "insecure context" do
      it "reports the insecure client context" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          HTTP::Client.new(host, tls: OpenSSL::SSL::Context::Client.insecure)
                                    # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports the default value of an argument" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          def connect(host, tls = OpenSSL::SSL::Context::Client.insecure)
                                # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "passes if the type is another one" do
        expect_no_issues low_rule, <<-CRYSTAL
          Other::Context::Client.insecure
          OpenSSL::SSL::Context::Server.insecure
          CRYSTAL
      end

      it "passes if the context is given another verify mode later on" do
        expect_no_issues low_rule, <<-CRYSTAL
          def client(ca)
            context = OpenSSL::SSL::Context::Client.insecure
            context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
            context.ca_certificates = ca
            context
          end
          CRYSTAL
      end

      it "reports if the verify mode is set to `NONE` later on" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context = OpenSSL::SSL::Context::Client.insecure
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports if another verify mode is given before" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context = OpenSSL::SSL::Context::Client.new
          context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          context = OpenSSL::SSL::Context::Client.insecure
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports if another verify mode is given to another context" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          other = OpenSSL::SSL::Context::Client.new
          context = OpenSSL::SSL::Context::Client.insecure
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          other.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          CRYSTAL
      end

      it "reports if another verify mode is given within another method" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context = OpenSSL::SSL::Context::Client.insecure
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}

          def verify(context)
            context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          end
          CRYSTAL
      end

      it "reports if the context is not given any verify mode" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context = OpenSSL::SSL::Context::Client.insecure
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.ca_certificates = ca
          CRYSTAL
      end
    end

    context "context built from a hash" do
      it "reports if the hash turns the verification off" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          OpenSSL::SSL::Context::Client.from_hash({"verify_mode" => "none"})
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports if the named tuple turns the verification off" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          OpenSSL::SSL::Context::Client.from_hash({verify_mode: "none"})
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "passes if the verification is left on" do
        expect_no_issues low_rule, <<-CRYSTAL
          OpenSSL::SSL::Context::Client.from_hash({"verify_mode" => "peer"})
          OpenSSL::SSL::Context::Client.from_hash({"ciphers" => "none"})
          OpenSSL::SSL::Context::Client.from_hash(params)
          CRYSTAL
      end

      it "passes if the context is given another verify mode later on" do
        expect_no_issues low_rule, <<-CRYSTAL
          context = OpenSSL::SSL::Context::Client.from_hash({"verify_mode" => "none"})
          context.verify_mode = OpenSSL::SSL::VerifyMode::PEER
          CRYSTAL
      end

      it "passes if the type is another one" do
        expect_no_issues low_rule, <<-CRYSTAL
          OpenSSL::SSL::Context::Server.from_hash({"verify_mode" => "none"})
          CRYSTAL
      end
    end

    context "assigned values" do
      it "reports a variable assigned `NONE`" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          mode = OpenSSL::SSL::VerifyMode::NONE
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a variable assigned another such variable" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          none = OpenSSL::SSL::VerifyMode::NONE
          mode = none
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a variable assigned `NONE` more than once" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          mode = OpenSSL::SSL::VerifyMode::NONE
          mode = :none
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a variable also assigned a conditional value at the medium level" do
        expect_no_issues subject, <<-CRYSTAL
          mode = OpenSSL::SSL::VerifyMode::NONE
          mode = insecure ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          context.verify_mode = mode
          CRYSTAL

        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          mode = OpenSSL::SSL::VerifyMode::NONE
          mode = insecure ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a variable also assigned another mode at the medium level" do
        expect_no_issues subject, <<-CRYSTAL
          mode = OpenSSL::SSL::VerifyMode::PEER
          mode = OpenSSL::SSL::VerifyMode::NONE if insecure
          context.verify_mode = mode
          CRYSTAL

        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          mode = OpenSSL::SSL::VerifyMode::PEER
          mode = OpenSSL::SSL::VerifyMode::NONE if insecure
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a variable assigned within a block" do
        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          mode = nil
          modes.each do |value|
            none = OpenSSL::SSL::VerifyMode::NONE
            mode = none
          end
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a constant" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          MODE = OpenSSL::SSL::VerifyMode::NONE
          context.verify_mode = MODE
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports an alias" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          alias Mode = OpenSSL::SSL::VerifyMode
          context.verify_mode = Mode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a constant assigned another constant" do
        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          DEFAULT = insecure ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          MODE = DEFAULT
          context.verify_mode = MODE
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports one of the values of a conditional at the medium level" do
        expect_no_issues subject, <<-CRYSTAL
          context.verify_mode = insecure ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          CRYSTAL

        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          context.verify_mode = insecure ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = insecure ? OpenSSL::SSL::VerifyMode::PEER : OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context.verify_mode = mode || OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports one of the values of a multiline conditional at the medium level" do
        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          mode =
            unless verify
              log
              OpenSSL::SSL::VerifyMode::NONE
            end
          context.verify_mode = mode
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}

          level =
            case verify
            when true then OpenSSL::SSL::VerifyMode::PEER
            else           OpenSSL::SSL::VerifyMode::NONE
            end
          context.verify_mode = level
          # ^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}

          other_level =
            case verify
            when false then OpenSSL::SSL::VerifyMode::NONE
            else            OpenSSL::SSL::VerifyMode::PEER
            end
          context.verify_mode = other_level
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "passes if a variable is assigned another mode" do
        expect_no_issues low_rule, <<-CRYSTAL
          mode = OpenSSL::SSL::VerifyMode::PEER
          context.verify_mode = mode
          CRYSTAL
      end

      it "passes if the variables are assigned each other" do
        expect_no_issues low_rule, <<-CRYSTAL
          foo = bar
          bar = foo
          foo = bar
          context.verify_mode = foo
          CRYSTAL
      end

      it "passes if the value is too far away" do
        expect_no_issues low_rule, <<-CRYSTAL
          a = OpenSSL::SSL::VerifyMode::NONE
          b = a
          c = b
          d = c
          e = d
          f = e
          context.verify_mode = f
          CRYSTAL
      end
    end

    context "conditions" do
      it "passes at the default level" do
        expect_no_issues subject, <<-CRYSTAL
          if insecure
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          end
          CRYSTAL
      end

      it "reports at the medium level" do
        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          if insecure
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          else
            context.verify_mode = :none
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end

          unless verify
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end

          case mode
          when "none"
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end

          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE if insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          insecure && context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
                    # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          verify || context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          context = OpenSSL::SSL::Context::Client.insecure if insecure
                  # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports a conditional value under a condition at the low level" do
        expect_no_issues medium_rule, <<-CRYSTAL
          if insecure
            context.verify_mode = lenient ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          end
          CRYSTAL

        expect_issue low_rule, <<-CRYSTAL, msg: msg_conditional
          if insecure
            context.verify_mode = lenient ? OpenSSL::SSL::VerifyMode::NONE : OpenSSL::SSL::VerifyMode::PEER
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "passes if `NONE` is passed to another method" do
        expect_no_issues low_rule, <<-CRYSTAL
          Connection.new(host, OpenSSL::SSL::VerifyMode::NONE)
          context.verify_mode == OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "reports within a block under a condition" do
        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          def connect(clients)
            if insecure
              clients.each do |client|
                client.tls.verify_mode = OpenSSL::SSL::VerifyMode::NONE
              # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
              end
            end
          end
          CRYSTAL
      end

      it "reports after a guard clause" do
        expect_no_issues subject, <<-CRYSTAL
          def context(verify)
            return OpenSSL::SSL::Context::Client.new if verify

            OpenSSL::SSL::Context::Client.insecure
          end
          CRYSTAL

        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          def context(verify)
            return OpenSSL::SSL::Context::Client.new if verify

            OpenSSL::SSL::Context::Client.insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "reports after a multiline guard clause" do
        expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
          def context(verify)
            if verify
              log
              return OpenSSL::SSL::Context::Client.new
            end

            OpenSSL::SSL::Context::Client.insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end

          def other_context(verify)
            if insecure
              log
            else
              return OpenSSL::SSL::Context::Client.new
            end

            OpenSSL::SSL::Context::Client.insecure
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "reports at the default level before a guard clause" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          def context(host)
            context = OpenSSL::SSL::Context::Client.new
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            return context if host.empty?

            context.ca_certificates = ca
            context
          end
          CRYSTAL
      end

      it "reports at the default level after a condition which doesn't return" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          def context(host)
            raise ArgumentError.new("No host") if host.empty?

            context = OpenSSL::SSL::Context::Client.new
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            context
          end
          CRYSTAL
      end
    end

    context "properties" do
      context "#opt_in_name_pattern" do
        it "reports within a matching method at the medium level" do
          expect_no_issues subject, <<-CRYSTAL
            def insecure_context(context)
              context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            end
            CRYSTAL

          expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
            def insecure_context(context)
              context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            end

            def skip_verification(clients)
              clients.each do |client|
                client.tls.verify_mode = OpenSSL::SSL::VerifyMode::NONE
              # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
              end
            end
            CRYSTAL
        end

        it "ignores the case" do
          expect_issue medium_rule, <<-CRYSTAL, msg: msg_conditional
            def connect_UNSAFE(context)
              context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            end
            CRYSTAL
        end

        it "allows to configure the pattern" do
          rule = TlsVerificationDisabled.new
          rule.opt_in_name_pattern = "lenient"

          expect_issue rule, <<-CRYSTAL, msg: msg_unconditional
            def insecure_context(context)
              context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
            end
            CRYSTAL

          expect_no_issues rule, <<-CRYSTAL
            def lenient_context(context)
              context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            end
            CRYSTAL
        end
      end
    end

    context "server contexts" do
      it "passes if the context is created as a server one" do
        expect_no_issues low_rule, <<-CRYSTAL
          context = OpenSSL::SSL::Context::Server.new
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE

          insecure_context = OpenSSL::SSL::Context::Server.insecure
          insecure_context.verify_mode = OpenSSL::SSL::VerifyMode::NONE

          hash_context = OpenSSL::SSL::Context::Server.from_hash(params)
          hash_context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "passes if the context is assigned a server one" do
        expect_no_issues low_rule, <<-CRYSTAL
          server_context = OpenSSL::SSL::Context::Server.new
          context = server_context
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "passes if the context is assigned a server one within a block" do
        expect_no_issues low_rule, <<-CRYSTAL
          context = nil
          servers.each do |server|
            server_context = OpenSSL::SSL::Context::Server.new
            context = server_context
          end
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          CRYSTAL
      end

      it "passes if the context is declared as a server one" do
        expect_no_issues low_rule, <<-CRYSTAL
          context : OpenSSL::SSL::Context::Server = build_context
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE

          def configure(context : OpenSSL::SSL::Context::Server)
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          end
          CRYSTAL
      end

      it "passes if the method returns a server context" do
        expect_no_issues low_rule, <<-CRYSTAL
          def build(config) : OpenSSL::SSL::Context::Server
            context = config.context
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
            context
          end
          CRYSTAL
      end

      it "reports if the context is of another type" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context = Other::Context::Server.new
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}

          client_context = OpenSSL::SSL::Context::Client.new
          client_context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}

          def configure(context : OpenSSL::SSL::Context::Client)
            context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          end
          CRYSTAL
      end

      it "reports if the contexts are assigned each other" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          foo = bar
          bar = foo
          foo = bar
          foo.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end

      it "reports if the context is created by another method of the server type" do
        expect_issue subject, <<-CRYSTAL, msg: msg_unconditional
          context = OpenSSL::SSL::Context::Server.default_client
          context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: %{msg}
          CRYSTAL
      end
    end
  end
end
