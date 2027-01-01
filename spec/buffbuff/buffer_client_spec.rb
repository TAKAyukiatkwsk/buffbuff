require 'spec_helper'
require 'buffbuff/buffer_client'

RSpec.describe Buffbuff::BufferClient do
  let(:client) { described_class.new("secret") }
  let(:channel) { described_class::Channel.new(id: "c1", service: "twitter", name: "example", type: "profile") }

  def stub_api(operation, body, status: 200)
    stub_request(:post, "https://api.buffer.com/").
      with(headers: { "Authorization" => "Bearer secret", "Content-Type" => "application/json" }) { |r| JSON.parse(r.body)["query"].include?(operation) }.
      to_return(status: status, body: body.is_a?(String) ? body : JSON.generate(body))
  end

  def have_sent_input(input)
    have_requested(:post, "https://api.buffer.com/").with { |r| JSON.parse(r.body)["variables"]["input"] == input }
  end

  it "should require API key" do
    expect { described_class.new("") }.to raise_error(described_class::Error, /BUFFER_API_KEY/)
  end

  it "should ignore surrounding whitespace of API key" do
    stub_request(:post, "https://api.buffer.com/").to_return(body: '{"data":{"account":{"organizations":[]}}}')
    described_class.new("secret\n").channels
    expect(WebMock).to have_requested(:post, "https://api.buffer.com/").with(headers: { "Authorization" => "Bearer secret" })
  end

  it "should reject API key with invalid characters without printing it" do
    ["secret\r\nX-Foo: 1", "sec ret", "秘密"].each do |key|
      expect { described_class.new(key) }.to raise_error(described_class::Error, "BUFFER_API_KEY contains invalid characters.")
    end
  end

  it "should not expose API key by inspect" do
    expect(client.inspect).not_to include("secret")
  end

  describe "#channels" do
    it "should return channels of all organizations except unsupported ones" do
      stub_api("GetOrganizations", { data: { account: { organizations: [{ id: "o1", name: "Org 1" }, { id: "o2", name: "Org 2" }] } } })
      stub_api("GetChannels", { data: { channels: [
        { id: "c1", service: "twitter", name: "example", type: "profile", isDisconnected: false },
        { id: "c2", service: "startPage", name: "example", type: "page", isDisconnected: false }
      ] } })

      expect(client.channels.map(&:to_s)).to eq(["twitter (example) in Org 1", "twitter (example) in Org 2"])
      %w[o1 o2].each do |id|
        expect(WebMock).to have_sent_input("organizationId" => id, "filter" => { "isLocked" => false }).once
      end
    end
  end

  describe "#create_post" do
    let(:success) { { data: { createPost: { post: { id: "p1" } } } } }

    it "should schedule in UTC" do
      stub_api("CreatePost", success)
      expect(client.create_post(channel, text: "Hi", due_at: Time.iso8601("2019-04-04T21:00:00+09:00"))).to eq("p1")
      expect(WebMock).to have_sent_input(
        "channelId" => "c1", "text" => "Hi", "schedulingType" => "automatic",
        "mode" => "customScheduled", "dueAt" => "2019-04-04T12:00:00.000Z"
      )
    end

    it "should post now without due_at" do
      stub_api("CreatePost", success)
      client.create_post(channel, text: "Hi")
      expect(WebMock).to have_sent_input("channelId" => "c1", "text" => "Hi", "schedulingType" => "automatic", "mode" => "shareNow")
    end

    it "should use notification for channels which can't be published automatically" do
      stub_api("CreatePost", success)
      instagram = described_class::Channel.new(id: "c2", service: "instagram", name: "example", type: "profile")
      client.create_post(instagram, text: "Hi")
      expect(WebMock).to have_sent_input("channelId" => "c2", "text" => "Hi", "schedulingType" => "notification", "mode" => "shareNow")
    end

    it "should raise mutation error" do
      stub_api("CreatePost", { data: { createPost: { message: "Queue limit reached" } } })
      expect { client.create_post(channel, text: "Hi") }.to raise_error(described_class::Error, "Queue limit reached")
    end

    it "should raise system error" do
      stub_api("CreatePost", { data: nil, errors: [{ message: "Not authorized", extensions: { code: "UNAUTHORIZED" } }] }, status: 401)
      expect { client.create_post(channel, text: "Hi") }.to raise_error(described_class::Error, "Not authorized (UNAUTHORIZED)")
    end

    it "should raise error on unexpected response" do
      stub_api("CreatePost", "<html>", status: 502)
      expect { client.create_post(channel, text: "Hi") }.to raise_error(described_class::Error, /HTTP 502/)
    end

    it "should raise error on timeout without retrying" do
      stub_request(:post, "https://api.buffer.com/").to_timeout
      expect { client.create_post(channel, text: "Hi") }.to raise_error(described_class::Error, /Could not connect/)
      expect(WebMock).to have_requested(:post, "https://api.buffer.com/").once
    end
  end
end
