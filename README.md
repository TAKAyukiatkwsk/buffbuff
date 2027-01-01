# Buffbuff

テンプレートを使ってBufferに投稿するCLIツールです。

[![CI](https://github.com/TAKAyukiatkwsk/buffbuff/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/TAKAyukiatkwsk/buffbuff/actions/workflows/ci.yml)

## Installation

- Add `gem "buffbuff", :github => "TAKAyukiatkwsk/buffbuff"` to your Gemfile
- and run `bundle install`

## Requirements

- Create an API key on https://publish.buffer.com/settings/api (available on the free plan)
    - It needs permission to read your account and to create posts (`account:read`, `posts:read` and `posts:write`).
    - Access tokens of the legacy Buffer API (`api.bufferapp.com`) don't work.
- Then set the API key to `BUFFER_API_KEY` environment variable.

## Usage

```sh
$ mkdir templates
$ touch templates/<template_name>.mustache # and edit mustache file
$ bundle exec buffbuff post <template_name> -d '2018-12-01T19:00:00+09:00' --args 'series_no=76' 'date=2018年12月15日(土)' 'title=年末LT大会＆ビアバッシュ！' 'description=この機会に一年を振り返りましょう。'
```

- `-d` is scheduling date on Buffer (String as ISO 8601). Without it, your post is published immediately.
- `--args` is variables to apply template file. This can be set multiples.

Your post is sent to all channels of all organizations your API key can access. They are listed before you confirm the post.
Instagram personal profiles and Facebook groups can't be published automatically, so the Buffer mobile app reminds you to publish by hand.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/TAKAyukiatkwsk/buffbuff.

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
