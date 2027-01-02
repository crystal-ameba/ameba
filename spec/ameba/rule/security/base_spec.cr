require "../../../spec_helper"

module Ameba::Rule::Security
  describe Confidence do
    describe "#lower" do
      it "returns the level below" do
        Confidence::High.lower.should eq Confidence::Medium
        Confidence::Medium.lower.should eq Confidence::Low
      end

      it "returns nil for the lowest level" do
        Confidence::Low.lower.should be_nil
      end
    end
  end

  describe Base do
    subject = SecurityRule.new

    describe "#catch" do
      it "ignores spec files" do
        source = Source.new("foo", "source_spec.cr")
        subject.catch(source).should be_valid
      end

      it "reports security issues for non-spec files" do
        source = Source.new("foo", "source.cr")
        subject.catch(source).should_not be_valid
      end
    end

    describe "#test" do
      it "passes the nodes with their scopes" do
        source = Source.new("foo { bar }", "source.cr")
        subject.catch(source).issues.map(&.message).should eq %w[foo bar]
      end
    end
  end
end
