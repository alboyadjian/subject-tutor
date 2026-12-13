import globals from 'globals';
import jsdoc from 'eslint-plugin-jsdoc';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import js from '@eslint/js';
import { FlatCompat } from '@eslint/eslintrc';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const compat = new FlatCompat({
  baseDirectory: __dirname,
  recommendedConfig: js.configs.recommended,
  allConfig: js.configs.all,
});

const SPEC_FILES = [
  '**/*.spec.js',
  '**/*.test.js',
  '**/*.vitest.js',
];

export default [
  {
    ignores: [
      'coverage/**',
      'log/**',
      'node_modules/**',
      'tmp/**',
      'vendor/**',
    ],
  },

  ...compat.extends('eslint:recommended'),
  ...compat.extends('google'),

  {
    languageOptions: {
      globals: {
        ...globals.browser,
      },
      // 2022 so private class members and class fields parse natively.
      ecmaVersion: 2022,
      sourceType: 'module',
    },

    plugins: { jsdoc },

    settings: {
      jsdoc: {
        tagNamePreference: {
          returns: 'return',
        },
      },
    },

    rules: {
      'max-len': ['error', 100],
      'object-curly-spacing': ['error', 'always', { objectsInObjects: false }],
      'comma-dangle': ['error', {
        arrays: 'always-multiline',
        objects: 'always-multiline',
        imports: 'always-multiline',
        exports: 'always-multiline',
        functions: 'never',
      }],
      'indent': ['error', 2, { CallExpression: { arguments: 1 } }],
      'quotes': ['error', 'single', { avoidEscape: true }],
      'jsdoc/require-jsdoc': ['warn', {
        require: { FunctionDeclaration: true, MethodDefinition: true, ClassDeclaration: true },
      }],
      'jsdoc/require-description': 'warn',
      'jsdoc/require-param': 'warn',
      'jsdoc/require-returns': 'warn',
      'jsdoc/check-param-names': 'warn',
      'jsdoc/check-types': 'warn',
      'jsdoc/valid-types': 'warn',
      'jsdoc/check-tag-names': 'warn',
      // Disable legacy rules (safety for Google config)
      'require-jsdoc': 'off',
      'valid-jsdoc': 'off',
    },
  },
  {
    files: ['*.mjs'],
    languageOptions: { globals: { ...globals.node }, ecmaVersion: 2022, sourceType: 'module' },
  },
  {
    files: SPEC_FILES,
    languageOptions: {
      globals: {
        ...globals.node,
        afterAll: true, afterEach: true, beforeAll: true, beforeEach: true,
        describe: true, expect: true, it: true, suite: true, test: true, vi: true,
      },
    },
    rules: { 'jsdoc/require-jsdoc': 'off', 'require-jsdoc': 'off' },
  },
];
