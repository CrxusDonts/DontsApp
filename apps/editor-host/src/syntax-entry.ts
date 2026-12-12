import { codeLowlight, normalizeSyntaxLanguage, syntaxLanguages } from '@dontsapp/editor/browser/syntax-languages';

Object.assign(globalThis, {
  dontsappCodeSyntax: {
    highlighter: codeLowlight,
    normalize: normalizeSyntaxLanguage,
    languages: syntaxLanguages,
  },
});
