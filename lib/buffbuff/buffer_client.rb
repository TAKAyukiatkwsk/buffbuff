require 'json'
require 'net/http'
require 'openssl'
require 'time'
require 'uri'

require 'buffbuff/buffer_client/channel'

module Buffbuff
  # Client for the Buffer GraphQL API (https://developers.buffer.com)
  class BufferClient
    class Error < StandardError; end

    ENDPOINT = URI("https://api.buffer.com/").freeze

    ORGANIZATIONS_QUERY = <<-GRAPHQL.freeze
      query GetOrganizations {
        account { organizations { id name } }
      }
    GRAPHQL

    CHANNELS_QUERY = <<-GRAPHQL.freeze
      query GetChannels($input: ChannelsInput!) {
        channels(input: $input) { id service name type isDisconnected }
      }
    GRAPHQL

    CREATE_POST_MUTATION = <<-GRAPHQL.freeze
      mutation CreatePost($input: CreatePostInput!) {
        createPost(input: $input) {
          ... on PostActionSuccess { post { id } }
          ... on MutationError { message }
        }
      }
    GRAPHQL

    def initialize(api_key = ENV["BUFFER_API_KEY"])
      @api_key = api_key.to_s.strip
      raise Error, "BUFFER_API_KEY is not set." if @api_key.empty?
      # Such a key can't be sent as an HTTP header
      raise Error, "BUFFER_API_KEY contains invalid characters." unless @api_key.b.match?(/\A[\x21-\x7e]+\z/n)
    end

    # Keep the API key out of debug output and error messages
    def inspect
      "#<#{self.class}>"
    end

    # Channels of all organizations which can receive posts
    def channels
      organizations = request(ORGANIZATIONS_QUERY)["account"]["organizations"]
      channels = organizations.flat_map do |organization|
        input = { organizationId: organization["id"], filter: { isLocked: false } }
        request(CHANNELS_QUERY, input: input)["channels"].map do |c|
          Channel.new(id: c["id"], service: c["service"], name: c["name"], type: c["type"],
                      organization: organization["name"], disconnected: c["isDisconnected"])
        end
      end

      channels.select(&:supported?)
    end

    # Posts immediately unless due_at (Time) is given
    def create_post(channel, text:, due_at: nil)
      input = {
        channelId: channel.id,
        text: text,
        schedulingType: channel.notification_only? ? "notification" : "automatic"
      }
      if due_at
        input.merge!(mode: "customScheduled", dueAt: due_at.getutc.iso8601(3))
      else
        input[:mode] = "shareNow"
      end

      result = request(CREATE_POST_MUTATION, input: input)["createPost"]
      raise Error, result["message"] || "Unexpected response from Buffer API." unless result["post"]

      result["post"]["id"]
    end

    private

    def request(query, variables = {})
      response = post_json(query: query, variables: variables)
      body = parse(response)

      if body["errors"] && !body["errors"].empty?
        error = body["errors"].first
        code = (error["extensions"] || {})["code"]
        raise Error, [error["message"], code && "(#{code})"].compact.join(" ")
      end
      unless response.is_a?(Net::HTTPSuccess) && body["data"]
        raise Error, "Unexpected response from Buffer API (HTTP #{response.code})."
      end

      body["data"]
    end

    def post_json(payload)
      http_request = Net::HTTP::Post.new(ENDPOINT)
      http_request["Authorization"] = "Bearer #{@api_key}"
      http_request["Content-Type"] = "application/json"
      http_request.body = JSON.generate(payload)

      Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: 30) do |http|
        # Never resend automatically, otherwise a post could be created twice
        http.max_retries = 0
        http.request(http_request)
      end
    rescue SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
      raise Error, "Could not connect to Buffer API: #{e.message}"
    end

    def parse(response)
      body = JSON.parse(response.body.to_s)
      body.is_a?(Hash) ? body : {}
    rescue JSON::ParserError
      {}
    end
  end
end
