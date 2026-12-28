# The shared hooks as Claude Code settings; a print run borrows the terminal, so interactive hooks skip it.
{
  hooks: map_values(map(
    (if .matcher then { matcher } else {} end)
    + {
      hooks: [
        {
          type: "command",
          command: ((if .interactive then "[ \"$CLAUDE_CODE_ENTRYPOINT\" = sdk-cli ] && exit 0; " else "" end) + "export AI_HARNESS=claude; " + .command)
        }
        + (if .async then { async } else {} end)
        + (if .timeout then { timeout } else {} end)
      ]
    }
  ))
}
