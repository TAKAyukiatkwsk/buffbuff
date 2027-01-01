require 'spec_helper'
require 'buffbuff/command'

RSpec.describe Buffbuff::Command do
  describe ".start" do
    it "should exit with status 1 on unknown command" do
      expect {
        expect { Buffbuff::Command.start(["unknown"]) }.to raise_error(SystemExit) { |e| expect(e.status).to eq(1) }
      }.to output(/Could not find command "unknown"/).to_stderr
    end
  end

  describe "post body" do
    # Renders the body and answers no to the confirmation
    def render_body(*args)
      allow_any_instance_of(Buffbuff::Command).to receive(:yes?).and_return(false)
      allow(Buffbuff::BufferClient).to receive(:new).and_return(double(channels: ["twitter (example)"]))
      command = Buffbuff::Command.new([], {args: args}, {app_path: File.join(File.dirname(__FILE__), '..', 'fixtures')})
      status = nil
      out = capture(:stdout) do
        begin
          command.post('test')
        rescue SystemExit => e
          status = e.status
        end
      end
      [out, status]
    end

    it "should accept values containing =" do
      out, status = render_body('key1=https://example.com/?a=1&b=2', 'key2=')
      expect(out).to include("Hello https://example.com/?a=1&b=2. My name is .")
      expect(status).to eq(0)
    end

    it "should not escape values as HTML" do
      out, = render_body('key1=Q&A', %q(key2=<"it's">))
      expect(out).to include(%q(Hello Q&A. My name is <"it's">.))
    end

    it "should reject arguments without key or value" do
      ['key1', '=value', ''].each do |arg|
        out, status = render_body(arg)
        expect(out).to include("Invalid argument: #{arg}.")
        expect(status).to eq(1)
      end
    end
  end

  describe "#list" do
    it "should print templates list" do
      allow(Dir).to receive(:glob) { ["templates/aaa.mustache", "templates/bbb.mustache", "templates/ccc.mustache"] }
      command = Buffbuff::Command.new([], {}, {app_path: 'foo'})
      expect(capture(:stdout) { command.list }).to eq("aaa\nbbb\nccc\n")
    end

    it "should print no templates message" do
      allow(Dir).to receive(:glob) { [] }
      command = Buffbuff::Command.new([], {}, {app_path: 'foo'})
      expect(capture(:stdout) { command.list }).to match(/There is no template files in templates directory\./)
    end
  end

  describe "#post" do
    let(:args) { { args: ['key1=value1', 'key2=value2'], d: '2019-04-04T21:00:00+09:00' } }
    let(:command) { Buffbuff::Command.new([], args, {app_path: File.join(File.dirname(__FILE__), '..', 'fixtures')}) }
    let(:answer) { "y" }
    let(:client) { instance_double(Buffbuff::BufferClient, channels: channels) }
    let(:channels) { [channel("1", "twitter"), channel("2", "mastodon")] }

    def channel(id, service, options = {})
      Buffbuff::BufferClient::Channel.new(**{ id: id, service: service, name: "example", type: "profile" }.merge(options))
    end

    # Returns output and exit status
    def run_post(template = 'test')
      status = 0
      out = capture(:stdout) do
        begin
          command.post(template)
        rescue SystemExit => e
          status = e.status
        end
      end
      [out, status]
    end

    before do
      allow(Thor::LineEditor).to receive(:readline).and_return(answer)
      allow(Buffbuff::BufferClient).to receive(:new).and_return(client)
      allow(client).to receive(:create_post)
    end

    it "should post to all channels" do
      out, status = run_post
      expect(out).to match(/^Hello value1. My name is value2./)
      expect(out).to match(/2019-04-04T21:00:00\+09:00/)
      expect(out).to match(/Succeeded/)
      expect(status).to eq(0)
      channels.each do |c|
        expect(client).to have_received(:create_post).
          with(c, text: "Hello value1. My name is value2.\n", due_at: Time.iso8601('2019-04-04T21:00:00+09:00')).once
      end
    end

    it "should post immediately without -d" do
      args.delete(:d)
      out, status = run_post
      expect(out).to match(/Will be posted immediately/)
      expect(status).to eq(0)
      expect(client).to have_received(:create_post).with(anything, hash_including(due_at: nil)).twice
    end

    it "should continue with other channels and exit with status 1 when a channel fails" do
      allow(client).to receive(:create_post).with(channels[0], anything).and_raise(Buffbuff::BufferClient::Error, "Queue limit reached")
      out, status = run_post
      expect(out).to match(/NG: twitter \(example\) - Queue limit reached/)
      expect(out).to match(/OK: mastodon \(example\)/)
      expect(out).to match(/Failed to post to 1 of 2 channels/)
      expect(status).to eq(1)
    end

    context "with a disconnected channel" do
      let(:channels) { [channel("1", "twitter", disconnected: true)] }

      it "should not post to it" do
        out, status = run_post
        expect(out).to match(/NG: twitter \(example\) - This channel is disconnected/)
        expect(status).to eq(1)
        expect(client).not_to have_received(:create_post)
      end
    end

    context "without channels" do
      let(:channels) { [] }

      it "should exit with status 1" do
        out, status = run_post
        expect(out).to match(/There is no channel/)
        expect(status).to eq(1)
      end
    end

    context "when answered no" do
      let(:answer) { "n" }

      it "should show channels but not post to them" do
        out, status = run_post
        expect(out).to match(/Will be posted to:\n  - twitter \(example\)\n  - mastodon \(example\)/)
        expect(status).to eq(0)
        expect(client).not_to have_received(:create_post)
      end
    end

    it "should print API error" do
      allow(client).to receive(:channels).and_raise(Buffbuff::BufferClient::Error, "Not authorized")
      out, status = run_post
      expect(out).to match(/Not authorized/)
      expect(status).to eq(1)
    end

    it "should reject invalid date" do
      args[:d] = "tomorrow"
      out, status = run_post
      expect(out).to match(/Invalid date: tomorrow/)
      expect(status).to eq(1)
      expect(Buffbuff::BufferClient).not_to have_received(:new)
    end
  end
end
