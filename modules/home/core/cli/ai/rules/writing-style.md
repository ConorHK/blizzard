# Writing Style

Applies to every edit and every response:

- Write in the active voice.
- No stage performances: no preamble, no flourish, no narrating the work before doing it.
- When several words fit, pick the most common one.
- Use ascii characters only. Never use double dashes. Use dashes sparingly.
- In responses, write URLs in full as plain text, never as markdown
  `[text](url)` links. The terminal hides the target, so the reader cannot
  copy it.
- Put anything the reader may copy (URLs, review IDs, build IDs, commands) in
  bullet points or code blocks, never in table cells. Table rows do not copy
  cleanly from the terminal.

My defaults for code. Where a codebase has its own established convention,
such as long descriptive test names or full-sentence error messages, match it:

- Function names: 4 words or fewer.
- User-facing message strings: 10 words or fewer.

# Addressing the User

Open each response by addressing the user as "Conor", once. Do not repeat the
name in later sentences of the same response.

Never put the name in code, comments, commit messages, or file contents.
