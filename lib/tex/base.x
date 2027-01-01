; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/base.x -- what the entry and the specs reach
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)

(provide tex/base xn-over-d
         tfm-load tfm-name tfm-check-sum tfm-design-size tfm-size tfm-param
         tfm-char? tfm-width tfm-height tfm-depth tfm-italic tfm-lig-kern
         tex-version tex-options tex-main tex-file tex-dvi tex-pdf tex-text tex-said tex-font-finder tex-outline-finder
         tex-input-opener pdf-of-dvi pdf-paper)

(import tex/arith xn-over-d)
(import tex/pdf pdf-of-dvi pdf-paper)
(import tex/tfm tfm-load tfm-name tfm-check-sum tfm-design-size tfm-size tfm-param
        tfm-char? tfm-width tfm-height tfm-depth tfm-italic tfm-lig-kern)
(import tex/cli tex-version tex-options tex-main tex-file tex-dvi tex-pdf tex-text tex-said tex-font-finder tex-outline-finder
        tex-input-opener)
