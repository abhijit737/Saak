// ESLint flat configuration for the Cloud Functions package.
//
// The rules below are the ones that catch mistakes the TypeScript compiler cannot. Style
// is left to the formatter: a lint rule that only reports formatting produces noise that
// trains people to ignore lint output, which is how the rules that matter get ignored too.

import eslint from '@eslint/js';
import tseslint from 'typescript-eslint';

export default tseslint.config(
  {
    // Build output and dependencies. Linting generated JavaScript reports problems nobody
    // can fix at the source.
    ignores: ['lib/**', 'node_modules/**', 'coverage/**'],
  },
  eslint.configs.recommended,
  // Type-aware linting. Considerably slower than the syntactic rules, and worth it: the
  // floating-promise and unnecessary-condition checks below need type information, and a
  // dropped promise in a Cloud Function means the work silently does not happen.
  ...tseslint.configs.recommendedTypeChecked,
  {
    languageOptions: {
      parserOptions: {
        projectService: true,
        tsconfigRootDir: import.meta.dirname,
      },
    },
    rules: {
      // A promise nobody awaits in a Function is work that may never run: the instance can
      // be frozen the moment the handler returns. This is the single most valuable rule here.
      '@typescript-eslint/no-floating-promises': 'error',
      '@typescript-eslint/no-misused-promises': 'error',

      // `any` defeats the point of the strict compiler settings. Explicit `unknown` plus a
      // narrowing guard is the pattern used throughout for untrusted input.
      '@typescript-eslint/no-explicit-any': 'error',

      // Unused code is either a leftover or a mistake, and both are worth surfacing.
      // Underscore-prefixed arguments are exempt, for a signature that has to match a
      // callback shape.
      '@typescript-eslint/no-unused-vars': [
        'error',
        { argsIgnorePattern: '^_', varsIgnorePattern: '^_' },
      ],

      // Prefer `??` over `||` for defaults. `||` treats 0 and '' as absent, which quietly
      // corrupts a numeric or string setting whose legitimate value is falsy.
      '@typescript-eslint/prefer-nullish-coalescing': 'error',

      // Cognitive complexity, expressed through the limits ESLint has. SonarQube enforces
      // the real metric in review; these keep the obvious cases out.
      complexity: ['warn', 15],
      'max-depth': ['warn', 4],
      'max-lines-per-function': ['warn', { max: 120, skipComments: true }],

      // Console output bypasses structured logging, so it arrives without a severity or a
      // correlation id and cannot be alerted on.
      'no-console': 'error',

      eqeqeq: ['error', 'always'],
      'no-return-await': 'error',
    },
  },
  {
    // Tests are held to the same correctness rules but not the same size limits: a thorough
    // table-driven test is legitimately long, and splitting it to satisfy a linter makes it
    // harder to read.
    files: ['**/*.test.ts'],
    rules: {
      'max-lines-per-function': 'off',
      '@typescript-eslint/no-non-null-assertion': 'off',
    },
  },
);
