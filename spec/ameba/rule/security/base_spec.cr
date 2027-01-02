require "../../../spec_helper"

module Ameba::Rule::Security
  describe Base do
    subject = SecurityRule.new

    describe "#catch" do
      it "ignores spec files" do
        source = Source.new(path: "source_spec.cr")
        subject.catch(source).should be_valid
      end

      it "reports security issues for non-spec files" do
        source = Source.new(path: "source.cr")
        subject.catch(source).should_not be_valid
      end
    end
  end
end
