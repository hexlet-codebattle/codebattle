import { useId } from 'react';

/**
 * The VibeBattle mark: the Codebattle logo's brackets and geometry with a V, in the VibeBattle
 * gradient where Codebattle uses red. The B follows the text colour, so it works in both themes.
 */
export function VibeLogo({ height = 32, title = 'VibeBattle' }: { height?: number; title?: string }) {
  const gradient = useId();
  return (
    <svg
      height={height}
      width={(height * 429) / 164}
      viewBox="0 0 429 164"
      fill="none"
      role="img"
      aria-label={title}
      xmlns="http://www.w3.org/2000/svg"
    >
      <defs>
        <linearGradient id={gradient} x1="0" y1="0" x2="429" y2="164" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#a855d8" />
          <stop offset="0.5" stopColor="#7c83d8" />
          <stop offset="1" stopColor="#5fb3cf" />
        </linearGradient>
      </defs>
      <g fill={`url(#${gradient})`}>
        <path d="M62 0H87L25 82H0L62 0Z" />
        <path d="M0 82H25L87 164H62L0 82Z" />
        <path d="M96 0H130L155 108L180 0H214L172 164H138L96 0Z" />
        <path d="M342 0H367L429 82H404L342 0Z" />
        <path d="M404 82H429L367 164H342L404 82Z" />
      </g>
      <g fill="currentColor">
        <path d="M221 0H249V164H221V0Z" />
        <path d="M221 0H312L297.5 28H221V0Z" />
        <path d="M312 0L348 51H315.5L297.5 28L312 0Z" />
        <path d="M348 51L333 79.5L319 73.5L305 67.5L315.5 51H348Z" />
        <path d="M221 67.5H333V95L221 94.5V67.5Z" />
        <path d="M305 95L333 79.5L348 112H315.5L305 95Z" />
        <path d="M297.5 136.5L315.5 112H348L312 164L297.5 136.5Z" />
        <path d="M221 137L297.5 136.5L312 164H221V137Z" />
      </g>
    </svg>
  );
}
