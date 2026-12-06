/// Публичные ссылки на юридические документы и проект.
const String privacyPolicyUrl =
    'https://github.com/hoiz1668/deepseek-client/blob/main/PRIVACY.md';
const String termsUrl =
    'https://github.com/hoiz1668/deepseek-client/blob/main/TERMS.md';
const String repositoryUrl = 'https://github.com/hoiz1668/deepseek-client';
const String issuesUrl = 'https://github.com/hoiz1668/deepseek-client/issues';
const String licenseUrl =
    'https://github.com/hoiz1668/deepseek-client/blob/main/LICENSE';

String privacyPolicyUrlFor(String languageCode) => languageCode == 'en'
    ? 'https://github.com/hoiz1668/deepseek-client/blob/main/PRIVACY.en.md'
    : privacyPolicyUrl;

String termsUrlFor(String languageCode) => languageCode == 'en'
    ? 'https://github.com/hoiz1668/deepseek-client/blob/main/TERMS.en.md'
    : termsUrl;
