# frozen_string_literal: true

source "https://rubygems.org"

gem "relaton", "~> 3.1"
gem "pubid", "~> 2.0", ">= 2.0.9"
# Pin psych: 5.3.0 breaks the YAML round-trip that check_data.rb depends on
# (key ordering / quoting). Same pin as relaton-data-sae and -oiml.
gem "psych", "~> 5.2.6"
# check_data.rb prints a line diff on a round-trip mismatch.
gem "diff-lcs", "~> 1.5"
gem "rake", "~> 13.0"

group :test do
  gem "rspec", "~> 3.13"
end
