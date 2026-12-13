---
trigger: glob
globs: "**/*_spec.rb"
description: "Do not wrap a single RSpec it in a context"
---

A `context` must contain two or more `it`s. Same for a `describe` that does not name a method or class. If it has one — when writing or after deleting examples — flatten it: fold the condition into the example name (`it 'does Y when X'`) and move example-only `let`/`before`/`subject` into the `it`. Keep `context` only to share setup across multiple examples.

```ruby
# ❌
context 'when the user is a guest' do
  before { sign_in(guest) }

  it 'redirects' do
    expect(response).to redirect_to(login_path)
  end
end

# ✅
it 'redirects when the user is a guest' do
  sign_in(guest)

  expect(response).to redirect_to(login_path)
end
```
