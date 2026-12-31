'use strict';
// Rules for finding and replacing text. They do not depend on the page.

/// Regular expression for what the user has entered. Throws a SyntaxError for an invalid one.
/// Params: options = isRegex, isCase and isWord
function searchPattern(text, {isRegex = false, isCase = false, isWord = false} = {}) {
  const letter = '[\\w\\u00c0-\\u024f]';
  const source = isRegex ? text : text.replace(/[\\^$.*+?()[\]{}|/]/g, '\\$&');
  if (isRegex) new RegExp(source); // A stray parenthesis must not close the group below
  return new RegExp(isWord ? `(?<!${letter})(?:${source})(?!${letter})` : source, isCase ? 'gm' : 'gim');
}

/// What takes the place of a match. With regular expressions, $1, $<name>, $& and \n have a meaning.
function expandReplacement(template, match, isRegex) {
  if (!isRegex) return template;
  return template.replace(/\\([nt\\])|\$(?:([$&])|<([^>]+)>|(\d{1,2}))/g, (whole, escape, sign, name, number) => {
    if (escape) return {n: '\n', t: '\t', '\\': '\\'}[escape];
    if (sign) return sign === '$' ? '$' : match[0];
    if (name) return match.groups ? match.groups[name] ?? '' : whole;
    // $12 is the first group and a 2 if there are not that many
    if (Number(number) > 0 && Number(number) < match.length) return match[Number(number)] ?? '';
    if (number.length === 2 && Number(number[0]) > 0 && Number(number[0]) < match.length) return (match[Number(number[0])] ?? '') + number[1];
    return whole;
  });
}

/// Matches with their position. Empty ones are left out, because there is nothing to show or to replace.
/// Returns: a list of from, to, line, column, the text of the first line and the replacement
function findMatches(text, pattern, {replacement = '', isRegex = false, limit = Infinity} = {}) {
  const result = [];
  let line = 0, start = 0;
  for (const match of text.matchAll(pattern)) {
    if (!match[0]) continue;
    if (result.length >= limit) break;
    for (let end; (end = text.indexOf('\n', start)) !== -1 && end < match.index; line++) start = end + 1;
    const end = text.indexOf('\n', start);
    result.push({from: match.index, to: match.index + match[0].length, line, column: match.index - start,
      text: text.slice(start, end === -1 ? text.length : end), replacement: expandReplacement(replacement, match, isRegex)});
  }
  return result;
}

/// Extension of a file in lower case, or an empty text.
function fileType(path) { return path.split('/').pop().match(/.\.([^.]+)$/)?.[1].toLowerCase() ?? ''; }

/// Sort files by `directory`, `age` or `size`. Files without a known age are always last.
/// Params: files = list of path, size and time
function sortFiles(files, key, isReversed = false) {
  const directory = path => path.split('/').slice(0, -1).join('/'), sign = isReversed ? -1 : 1;
  const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  const byPath = (a, b) => compare(directory(a.path), directory(b.path)) || compare(a.path, b.path);
  return [...files].sort((a, b) => {
    if (key === 'directory') return sign * byPath(a, b);
    // Newest and largest first
    if (key === 'size') return sign * (b.size - a.size) || byPath(a, b);
    if (!a.time || !b.time) return (a.time ? 0 : 1) - (b.time ? 0 : 1) || byPath(a, b);
    return sign * (b.time - a.time) || byPath(a, b);
  });
}
