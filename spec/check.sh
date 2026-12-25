#!/bin/sh
set -eu
MIX_ENV=test mix test spec/spec_test.exs
