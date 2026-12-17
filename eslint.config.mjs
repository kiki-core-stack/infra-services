import { antfu } from '@antfu/eslint-config';
import { createBaseConfigs } from '@kikiutils/eslint-config/base';

export default antfu(
    {
        ignores: [
            // Lint only the allowlisted files below.
            '**/*.*',
            '!.vscode/',
            '!.vscode/**/*.json',
            '!**/*.js',
            '!**/*.yaml',
            '!eslint.config.mjs',
            '!package.json',
            // `!**/*.yaml` re-includes the lockfile that antfu ignores by default.
            'pnpm-lock.yaml',
        ],
    },
    createBaseConfigs(),
);
