const { execFileSync } = require("node:child_process");
const { closeMainWindow } = require("@raycast/api");

exports.default = async () => {
  await closeMainWindow();
  execFileSync("/usr/bin/open", ["-g", "sift://toggle"]);
};
