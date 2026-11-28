.include "inc/famistudio.inc"
.segment "LOADER"
.org $8000

; temporary location for variables
NameTableDestination = $08
TitleScrollOffset = $0a
TitleScrollAmount = $0b

;-------------------------------------------------------------------------------------
; INIT CODE & CORE LOOP

StartLoader:
        ldy #<Memory_ColdBoot       ;clear memory up to $07fd
        ldx #>Memory_ColdBoot
        jsr InitializeMemory
        lda #$55                    ;check for warm boot (reset) by looking for
        cmp WarmBootValidation      ;the presence of 0xaa55 reset signature
        bne ColdBoot                ;skip the following if not present
        asl
        cmp WarmBootValidation+1
        bne ColdBoot
        lda #1                      ;if warm boot, skip disclaimer screen
        sta OperMode
        jmp PrepareLoader
ColdBoot:
        lda #$55                    ;write reset signature of 0xaa55 at $07fe-$07ff
        sta WarmBootValidation
        asl
        sta WarmBootValidation+1
PrepareLoader:
        jsr CheckSaveData

        ; (TO-DO: improve this)
        lda #$01                  ;set CHR banks for menu    
        sta Mirror_CHRBank_0
        lda #$03
        sta Mirror_CHRBank_1
        lda #$06
        sta Mirror_CHRBank_2
        lda #$0a
        sta Mirror_CHRBank_3
        lda #$0b
        sta Mirror_CHRBank_4
        lda #$0e
        sta Mirror_CHRBank_5
        lda #$12
        sta Mirror_CHRBank_6
        lda #$13
        sta Mirror_CHRBank_7

        inc DisableScreenFlag       ;tell NMI to keep rendering disabled
        lda #0
        sta Mirror_PPU_SCROLL1      ;set scroll before split
        sta Mirror_PPU_SCROLL2
        lda #0                      ;init famistudio sound driver
        sta SoundEngineSet
        ldy #>music_data_smb_complete_menu
        ldx #<music_data_smb_complete_menu
        jsr famistudio_init
        lda #0                      ;play menu song
        jsr famistudio_music_play
        lda #%10000000              ;enable NMI handler
        sta NMIFlags
        lda #%00000000              ;set IRQ mode
        sta IRQSelect
        lda #%10001000              ;set up pattern table arrangment
        jsr WritePPUReg1            ;and enable NMIs
        cli                         ;enable IRQs
@nmi_wait:
        bit NMIFlags                ;wait until NMI finishes
        bvc @nmi_wait
        inc FrameCounter            ;increment frame counter for flashing palette
        jsr CoreLoaderRoutines      ;run core routines
        jsr ChangePalette
        lda NMIFlags                ;clear NMI acknowledgement bit and wait for next NMI
        and #%10111111
        sta NMIFlags
        jmp @nmi_wait

;-------------------------------------------------------------------------------------
; STATE MACHINES

CoreLoaderRoutines:
        lda OperMode
        ldx OperMode_Task
        jsr JumpEngine

        .word DisclaimerTasks
        .word GameSelectTasks
        .word OptionsTasks

DisclaimerTasks:
        txa
        jsr JumpEngine

        .word DisableScreen
        .word ClearScreen
        .word Dis_SetPalette
        .word Dis_WriteMessage
        .word Dis_InitVariables
        .word Dis_ScrollMessage

GameSelectTasks:
        txa
        jsr JumpEngine

        .word DisableScreen
        .word ClearScreen
        .word Sel_SetPalette
        .word Sel_DisplayGameSelect
        .word Sel_RenderTitleScreen
        .word Sel_PrepMenu
        .word Sel_RunMenu
        .word Sel_ScrollNewTitle
        .word Sel_LoadIntoGame

OptionsTasks:
        txa
        jsr JumpEngine

        .word DisableScreen
        .word ClearScreen
        .word Opt_Init
        .word Opt_Prep
        .word Opt_Run

DoNothing:
        rts

;-------------------------------------------------------------------------------------
; COMMON TASKS

DisableScreen:
        inc DisableScreenFlag           ; disable rendering
        lda #$00                        ; disable IRQ generation
        sta IRQUpdateFlag
        sta Mirror_PPU_SCROLL1          ; reset scroll position
        sta Mirror_PPU_SCROLL2
NextTask:
        inc OperMode_Task               ; move onto next task
        rts

ClearScreen:
        lda #FME7_Nametables            ;set horizontal nametable arrangement
        sta FME7_COMMAND                ;(TO-DO: Handle in NMI)
        lda #$00
        sta FME7_PARAMETER
        jsr MoveAllSpritesOffscreen     ; hide all sprites
        jsr InitializeNameTables        ; initialize nametables
        jmp NextTask                    ; next task

;-------------------------------------------------------------------------------------
; DISCLAIMER TASKS

Dis_PaletteData:
      .byte $3f,$00,32
      .byte $0f,$30,$0f,$0f
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$0f,$0f,$0f
Dis_PaletteData_End:

Dis_SetPalette:
      ldx VRAM_Buffer_Offset
      ldy #0
@copy_palette:
      lda Dis_PaletteData,y           ; copy palette for disclaimer screen
      sta VRAM_Buffer,x               ; store in VRAM buffer
      inx
      iny
      cpy #Dis_PaletteData_End-Dis_PaletteData
      bcc @copy_palette
      stx VRAM_Buffer_Offset          ; update buffer offset
      jmp NextTask                    ; next task

Dis_MessageData:
      .byte $28,$08,17,"SUPER MARIO BROS."
      .byte $28,$2c,08,"COMPLETE"
      .byte $28,$64,22,"THIS PROJECT IS A FREE"
      .byte $28,$84,24,"FAN-MADE ROM HACK AND IS"
      .byte $28,$a4,23,"NOT AFFILIATED WITH NOR"
      .byte $28,$c4,21,"ENDORSED BY NINTENDO."
Dis_MessageData_End:

Dis_WriteMessage:
      lda #FME7_Nametables            ;set vertical nametable arrangement
      sta FME7_COMMAND                ;(TO-DO: Handle in NMI)
      lda #$01
      sta FME7_PARAMETER
      ldx VRAM_Buffer_Offset
      ldy #0
@copy_message:
      lda Dis_MessageData,y           ; copy message for disclaimer screen
      sta VRAM_Buffer,x               ; store in VRAM buffer
      inx
      iny
      cpy #Dis_MessageData_End-Dis_MessageData
      bcc @copy_message
      stx VRAM_Buffer_Offset          ; update buffer offset
      jmp NextTask                    ; next task

Dis_InitVariables:
      lda #240                      ; set message duration timer for 4 seconds
      sta TimerControl
      lda #$00
      sta DisableScreenFlag           ; enable rendering
      jmp NextTask

Dis_ScrollMessage:
      lda PressedJoypadBits           ; skip this sequence if start button pressed
      and #Start_Button
      bne @close_disclaimer
@check_scroll:
      lda Mirror_PPU_SCROLL2          ; has message reached final destination?
      cmp #174
      bcs @decrement_timer
      inc Mirror_PPU_SCROLL2          ; no, scroll it at a rate of 2 pixels per frame
      inc Mirror_PPU_SCROLL2
      rts
@decrement_timer:
      dec TimerControl                ; has the timer expired?
      bne @exit                       ; if not, leave 
@close_disclaimer:
      lda #1                          ; bring up game select menu
      sta OperMode
      lda #0
      sta OperMode_Task
@exit:
      rts

;-------------------------------------------------------------------------------------
; GAME SELECT MENU TASKS

Sel_PaletteData: ; (TO-DO: Find better way to handle this)
      .byte $3f,$00,32
      .byte $0f,$30,$12,$0c
      .byte $0f,$36,$17,$07
      .byte $0f,$0f,$0f,$0f
      .byte $0f,$27,$17,$07
      .byte $0f,$16,$27,$18
      .byte $0f,$1a,$30,$27
      .byte $0f,$16,$30,$27
      .byte $0f,$0f,$30,$10
      .byte $00
Sel_PaletteData_End:

Sel_SetPalette:
      ldx VRAM_Buffer_Offset
      ldy #0
@copy_palette:
      lda Sel_PaletteData,y           ; copy palette for game select screen
      sta VRAM_Buffer,x               ; store in VRAM buffer
      inx
      iny
      cpy #Sel_PaletteData_End-Sel_PaletteData
      bcc @copy_palette
      stx VRAM_Buffer_Offset          ; update buffer offset
      jmp NextTask                    ; next task

Sel_OptionNameData:
        .byte $20,$86,20,"SUPER MARIO COMPLETE"
        .byte $20,$a6,17,"SUPER MARIO BROS."
        .byte $20,$c6,19,"SUPER MARIO BROS. 2"
        .byte $20,$e6,21,"VS. SUPER MARIO BROS."
        .byte $21,$06,20,"ALL NIGHT NIPPON SMB"
        .byte $21,$26,8,"SETTINGS"
        .byte $00
Sel_OptionNameData_End:

Sel_DisplayGameSelect:
      ldx VRAM_Buffer_Offset
      ldy #0
@copy_message:
      lda Sel_OptionNameData,y        ; copy game select option names
      sta VRAM_Buffer,x               ; store in VRAM buffer
      inx
      iny
      cpy #Sel_OptionNameData_End-Sel_OptionNameData
      bcc @copy_message
      stx VRAM_Buffer_Offset          ; update buffer offset
      ldx #4                          ; draw border around options
      ldy #3
      lda #22
      sta $00
      lda #6
      sta $01
      lda #0
      sta $06
      jsr DrawArbitraryTextbox
      jmp NextTask                    ; next task

Sel_RenderTitleScreen:
        lda TitleScrollOffset
        bne DrawNextFiveColumns
        sta NameTableDestination
        jsr WriteAttributeData
        lda #4
        sta TitleScrollOffset
DrawNextFiveColumns:
        clc
        adc #5
        sta $04
        cmp #30
        bcs DoneWithTitleScreen
DrawTitleColumnsLoop:
        jsr WriteTitleColumn
        inc TitleScrollOffset
        lda TitleScrollOffset
        cmp $04
        bcc DrawTitleColumnsLoop
        rts
DoneWithTitleScreen:
        inc OperMode_Task
        rts

Sel_PrepMenu:
        lda #$00
        sta DisableScreenFlag
        jsr DrawMainMenuCursor
        lda #$40                    ;set IRQ select for scroll split
        sta IRQSelect
.ifdef PAL
        lda #$82                    ;set IRQ timer value for scroll split
        sta IRQTimer_Low
        lda #$44
        sta IRQTimer_High
.else
        lda #$e7                    ;set IRQ timer value for scroll split
        sta IRQTimer_Low
        lda #$32
        sta IRQTimer_High
.endif
        inc IRQUpdateFlag
        lda #$00                    ;set scroll position before split
        sta Mirror_PPU_SCROLL1
        sta Mirror_PPU_SCROLL2
        inc OperMode_Task
        rts

MenuCursorData:
  .byte SPR_LIFT, $02, $27

MenuCursorY:
  .byte $1f, $27, $2f, $37, $3f, $47

Sel_RunMenu:
        lda #<ContinueMenuSelect
        sta $00
        lda #>ContinueMenuSelect
        sta $01
        lda #6
        jsr MenuSelectionLogic
        bcs CheckForSelection
        cpx #$00
        bne UpdateMenuSelection
        rts
UpdateMenuSelection:
        ldy #$08
        lda #0
        cpx #$02
        beq :+
        ldy #$f8
        lda #31
:       sty TitleScrollAmount
        sta TitleScrollOffset
        lda NameTableDestination
        eor #%00000001
        sta NameTableDestination
        jsr WriteAttributeData
        inc OperMode_Task
DrawMainMenuCursor:
        ldy #$02
:       lda MenuCursorData,y     ;set up cursor sprite tile, attribute
        sta Sprite_Data+1,y      ;and X position in sprite OAM data
        dey
        bpl :-
        ldy ContinueMenuSelect
        lda MenuCursorY,y        ;set Y position based on the selection
        sta Sprite_Data
        rts

CheckForSelection:
        lda PressedJoypadBits
        and #Start_Button+A_Button
        bne DoSelection
        rts
DoSelection:
        inc DisableScreenFlag
        dec IRQUpdateFlag
        lda ContinueMenuSelect
        cmp #$05
        bcc :+
        lda #2
        sta OperMode
        lda #0
        sta OperMode_Task
        rts
:       inc OperMode_Task
        inc OperMode_Task
        rts

WriteAttributeData:
        ldx VRAM_Buffer_Offset
        lda NameTableDestination
        asl
        asl
        clc
        adc #$23
        sta VRAM_Buffer,x
        lda #$d8
        sta VRAM_Buffer+1,x
        lda #$40+32
        sta VRAM_Buffer+2,x
        ldy #32
        lda #$55
        sta VRAM_Buffer+3,x
        lda #$00
        sta VRAM_Buffer+4,x
        txa
        clc
        adc #4
        sta VRAM_Buffer_Offset
        rts

Sel_ScrollNewTitle:
        jsr WriteTitleColumn
        lda TitleScrollAmount
        bpl ScrollRight
        eor #$ff
        clc
        adc #$01
        sta $00
        lda ScreenEdge_X_Pos
        sec
        sbc $00
        sta ScreenEdge_X_Pos
        bcs :+
        lda ScreenEdge_PageLoc
        eor #%00000001
        sta ScreenEdge_PageLoc
:       dec TitleScrollOffset
        bpl ExitTitleScroll
        bmi StopTitleScroll
ScrollRight:
        clc
        adc ScreenEdge_X_Pos
        sta ScreenEdge_X_Pos
        bcc :+
        lda ScreenEdge_PageLoc
        eor #%00000001
        sta ScreenEdge_PageLoc
:       inc TitleScrollOffset
        lda TitleScrollOffset
        cmp #32
        bcc ExitTitleScroll
StopTitleScroll:
        dec OperMode_Task
        lda #$00
        sta TitleScrollOffset
ExitTitleScroll:
        rts

WriteTitleColumn:
        lda TitleScrollOffset
        cmp #4
        bcc SkipTitleColumn
        cmp #29
        bcs SkipTitleColumn
        sta $00 ; col index
        ldy ContinueMenuSelect
        cpy #$05
        bne UseScrollOffset
        lda #4
UseScrollOffset:
        sec
        sbc #4
        ldx #$02
        ldy #4
        jsr MultByPow2
        lda ContinueMenuSelect
        asl
        tax
        lda GameTitlePointers,x
        clc
        adc $02
        sta $02
        lda GameTitlePointers+1,x
        adc $03
        sta $03
        lda NameTableDestination
        asl
        asl
        sta $01 ; nt << 2
        ldx VRAM_Buffer_Offset
        lda #$80
        clc
        adc $00
        sta VRAM_Buffer+1,x
        lda #$21
        adc $01
        sta VRAM_Buffer,x
        lda #$80+16
        sta VRAM_Buffer+2,x
        ldy #$00
CopyTitleColumn:
        lda ($02),y
        sta VRAM_Buffer+3,x
        inx
        iny
        cpy #16
        bcc CopyTitleColumn
        lda #$00
        sta VRAM_Buffer+3,x
        txa
        clc
        adc #3
        sta VRAM_Buffer_Offset
SkipTitleColumn:
        rts

GameTitlePointers:
        .word SMBCompleteTitle
        .word SMB1Title
        .word SMB2Title
        .word VSSMBTitle
        .word ANNSMBTitle
        .word OptionsGraphic

SMBCompleteTitle:
        ;.byte 5, $23, BG_LOGO+9, $40+32, $55
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_LOGO, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+5, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+8, BG_LOGO+$0A, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$0b, BG_LOGO+$0D, BG_LOGO+$0F, BG_LOGO+$20, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$12, BG_LOGO+$15, BG_LOGO+$12, BG_LOGO+$29, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$1F, BG_LOGO+$1C, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$11, BG_LOGO+$1A, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$20, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$15, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$11, BG_LOGO+$1A, BG_LOGO+6, BG_BLANK
        .byte BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$12, BG_LOGO+$29, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$11, BG_LOGO+$1A, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$29, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$16, BG_LOGO+$39, BG_LOGO+$3B, BG_LOGO+$3D, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$12, BG_LOGO+$3A, BG_LOGO+$3C, BG_LOGO+$3E, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$29, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0A, BG_LOGO+$1E, BG_LOGO+$0C, BG_LOGO+$0E, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$1D, BG_LOGO+$1B, BG_LOGO+$11, BG_LOGO+$0F, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK
        .byte BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$19, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK
        .byte BG_LOGO+2, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+7, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK

SMB1Title:
        ;.byte 5, $23, BG_LOGO+9, $40+32, $55
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+5, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+8, BG_LOGO+$0A, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$0b, BG_LOGO+$0D, BG_LOGO+$0F, BG_LOGO+$20, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$1F, BG_LOGO+$1C, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$11, BG_LOGO+$1A, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$15, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$11, BG_LOGO+$22, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0A, BG_LOGO+$1E, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$1D, BG_LOGO+$1B, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+2, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+7, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK

SMB2Title:
        ;.byte 36, $23, BG_LOGO+9, 32, $55, $55, $55, $55, $55, $55, $55, $55, $55, $55, $55, $55, $55, $55, BG_LOGO+6, $55, $55, $55, $55, $55, $55, $55, BG_LOGO+$0E, $55, $55, $55, $55, $55, $55, $55, $55, $55
        .byte BG_BLANK, BG_BLANK, BG_LOGO, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+5, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+8, BG_LOGO+$0A, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$0b, BG_LOGO+$0D, BG_LOGO+$0F, BG_LOGO+$20, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$1F, BG_LOGO+$1C, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$11, BG_LOGO+$1A, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$15, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$9, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$11, BG_LOGO+$22, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0A, BG_LOGO+$1E, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$1D, BG_LOGO+$1B, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$25, BG_LOGO+$27, BG_LOGO+$16, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$26, BG_LOGO+$28, BG_LOGO+$12, BG_LOGO+$29, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+2, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+7, BG_BLANK, BG_BLANK, BG_BLANK

VSSMBTitle:
        ;.byte 5, $23, BG_LOGO+9, $40+32, $55
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+5, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$2B, BG_LOGO+$2D, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$2C, BG_LOGO+$2E, BG_LOGO+$20, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$08, BG_LOGO+$0A, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$0B, BG_LOGO+$0D, BG_LOGO+$0F, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$1F, BG_LOGO+$1C, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$08, BG_LOGO+$0A, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$0B, BG_LOGO+$0D, BG_LOGO+$0F, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$11, BG_LOGO+$1A, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$08, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$11, BG_LOGO+$22, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$15, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$19, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0A, BG_LOGO+$1E, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$1D, BG_LOGO+$1B, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+2, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+7, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK

ANNSMBTitle:
        ;.byte 5, $23, BG_LOGO+9, $40+32, $55
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+3, BG_LOGO+5, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$2F, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$30, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$20, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$31, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$32, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$33, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$1F, BG_LOGO+$1C, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$34, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$35, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$36, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$37, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$38, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$08, BG_LOGO+$0A, BG_LOGO+$0C, BG_LOGO+$0E, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+6, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$0B, BG_LOGO+$0D, BG_LOGO+$0F, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$11, BG_LOGO+$22, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$10, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$0F, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$13, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$11, BG_LOGO+$1A, BG_BLANK+2, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$08, BG_LOGO+$13, BG_LOGO+$0C, BG_LOGO+$0E, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$12, BG_LOGO+$14, BG_LOGO+$12, BG_LOGO+$15, BG_LOGO+8, BG_LOGO+$13, BG_LOGO+$0A, BG_LOGO+$1E, BG_LOGO+$0C, BG_LOGO+$23, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$16, BG_LOGO+$13, BG_LOGO+$13, BG_LOGO+$19, BG_LOGO+$9, BG_LOGO+$1C, BG_LOGO+$1D, BG_LOGO+$1B, BG_LOGO+$11, BG_LOGO+$24, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+1, BG_LOGO+$09, BG_LOGO+$17, BG_LOGO+$18, BG_LOGO+$19, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_BLANK+2, BG_LOGO+$10, BG_LOGO+$21, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_LOGO+2, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+4, BG_LOGO+7, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
		
OptionsGraphic:
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK

;-------------------------------------------------------------------------------------
; OPTIONS MENU TASKS

Opt_RowIndex = $e0
Opt_GfxAddr = $e1
Opt_GfxPtr = $e3
Opt_TopRow = $e6
Opt_CursorY = $e7
Opt_ScrollType = $e8
Opt_TargetRow = $e9

Opt_SelIndex = $ea
; sel struct
Opt_SelStruct = $eb
Opt_SelMemory = $ed
Opt_OptionCount = $ef

Opt_GfxAddrLo = Opt_GfxAddr
Opt_GfxAddrHi = Opt_GfxAddr+1
Opt_GfxPtrLo = Opt_GfxPtr
Opt_GfxPtrHi = Opt_GfxPtr+1
Opt_SelStructLo = Opt_SelStruct
Opt_SelStructHi = Opt_SelStruct+1
Opt_SelMemoryLo = Opt_SelMemory
Opt_SelMemoryHi = Opt_SelMemory+1

Opt_VisibleRows = 20

Opt_GfxBlank:
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
Opt_GfxTop:
        .byte BG_BORDER, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1
        .byte BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1
        .byte BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+2
Opt_GfxEmpty:
        .byte BG_BORDER+3, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BORDER+3
Opt_GfxBottom:
        .byte BG_BORDER+4, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1
        .byte BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1
        .byte BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+1, BG_BORDER+5

Opt_GfxDifficulty:
        .byte BG_BORDER+3, BG_BLANK
        .byte "DIFFICULTY"
        .byte "................"
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxMarioPalette:
        .byte BG_BORDER+3, BG_BLANK
        .byte "MARIO PALETTE"
        .byte "............."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxLuigiPalette:
        .byte BG_BORDER+3, BG_BLANK
        .byte "LUIGI PALETTE"
        .byte "............."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxLuigiPhysics:
        .byte BG_BORDER+3, BG_BLANK
        .byte "LUIGI PHYSICS"
        .byte "............."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxSpinyEggBehavior1:
        .byte BG_BORDER+3, BG_BLANK
        .byte "SPINY EGG"
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxSpinyEggBehavior2:
        .byte BG_BORDER+3, BG_BLANK
        .byte "BEHAVIOR"
        .byte ".................."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxWarpZoneScroll:
        .byte BG_BORDER+3, BG_BLANK
        .byte "WARP ZONE SCROLL"
        .byte ".........."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxTimerSpeed:
        .byte BG_BORDER+3, BG_BLANK
        .byte "TIMER SPEED"
        .byte "..............."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxCoinBonus:
        .byte BG_BORDER+3, BG_BLANK
        .byte "COIN BONUS."
        .byte "..............."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxFontSelection:
        .byte BG_BORDER+3, BG_BLANK
        .byte "FONT SELECTION"
        .byte "............"
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxTilesetSelection1:
        .byte BG_BORDER+3, BG_BLANK
        .byte "TILESET"
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK, BG_BLANK
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxTilesetSelection2:
        .byte BG_BORDER+3, BG_BLANK
        .byte "SELECTION"
        .byte "................."
        .byte BG_BLANK, BG_BORDER+3
Opt_GfxAnimatedTiles:
        .byte BG_BORDER+3, BG_BLANK
        .byte "ANIMATED TILES"
        .byte "............"
        .byte BG_BLANK, BG_BORDER+3

Opt_GfxTable:
        .word Opt_GfxBlank              ; 0
        .word Opt_GfxBlank              ; 1
        .word Opt_GfxTop                ; 2
        .word Opt_GfxEmpty              ; 3
        .word Opt_GfxDifficulty         ; 4
        .word Opt_GfxEmpty              ; 5
        .word Opt_GfxMarioPalette       ; 6
        .word Opt_GfxEmpty              ; 7
        .word Opt_GfxLuigiPalette       ; 8
        .word Opt_GfxEmpty              ; 9
        .word Opt_GfxLuigiPhysics       ; 10
        .word Opt_GfxEmpty              ; 11
        .word Opt_GfxSpinyEggBehavior1  ; 12
        .word Opt_GfxSpinyEggBehavior2  ; 13
        .word Opt_GfxEmpty              ; 14
        .word Opt_GfxWarpZoneScroll     ; 15
        .word Opt_GfxEmpty              ; 16
        .word Opt_GfxTimerSpeed         ; 17
        .word Opt_GfxEmpty              ; 18
        .word Opt_GfxCoinBonus          ; 19
        .word Opt_GfxEmpty              ; 20
        .word Opt_GfxFontSelection      ; 21
        .word Opt_GfxEmpty              ; 22
        .word Opt_GfxTilesetSelection1  ; 23
        .word Opt_GfxTilesetSelection2  ; 24
        .word Opt_GfxEmpty              ; 25
        .word Opt_GfxAnimatedTiles      ; 26
        .word Opt_GfxEmpty              ; 27
        .word Opt_GfxBottom             ; 28
Opt_GfxTableEnd:

Opt_QueueRowGfx:
        sta $00
        jsr Opt_CalcGfxAddr
        lda $00
        asl                     ; get gfx pointer
        tax
        lda Opt_GfxTable,x
        sta Opt_GfxPtrLo
        lda Opt_GfxTable+1,x
        sta Opt_GfxPtrHi
        lda VRAM_Buffer_Offset  ; adjust buffer offset
        clc
        adc #33
        tax
        sta VRAM_Buffer_Offset
        lda Opt_GfxAddrHi       ; ppu hi
        sta VRAM_Buffer-33,x
        lda Opt_GfxAddrLo       ; ppu lo
        sta VRAM_Buffer-32,x
        lda #30
        sta VRAM_Buffer-31,x    ; literal 30
        ldy #29                 ; prep Y for loop
Opt_WriteBuffer:
        lda (Opt_GfxPtr),y      ; write option line
        sta VRAM_Buffer-1,x
        dex
        dey
        bpl Opt_WriteBuffer

        ; may need to write option text
        ldx #(Opt_SelTableEnd-Opt_SelTable-1)/2
Opt_ChkForSelRow:
        txa                     ; mult by 2
        asl
        tay
        lda Opt_SelTable,y      ; get struct ptr
        sta Opt_SelStructLo
        lda Opt_SelTable+1,y
        sta Opt_SelStructHi
        ldy #Opt_TextRowOffset
        lda $00                 ; compare printed row number
        cmp (Opt_SelStruct),y   ; match with cursor row?
        beq Opt_GetTextAddr     ; yes, more work to do
        dex
        bpl Opt_ChkForSelRow
        rts

Opt_QueueText:
        asl
        tay
        lda Opt_SelTable,y      ; get struct ptr
        sta Opt_SelStructLo
        lda Opt_SelTable+1,y
        sta Opt_SelStructHi
        ldy #Opt_TextRowOffset
        lda (Opt_SelStruct),y
        jsr Opt_CalcGfxAddr
Opt_GetTextAddr:
        ldx VRAM_Buffer_Offset  ; load buffer offset
        ldy #Opt_TextLengthOffset
        lda (Opt_SelStruct),y   ; get text length
        sta VRAM_Buffer+2,x
        lda #28                 ; set ppu addr lo
        sec
        sbc VRAM_Buffer+2,x
        clc
        adc Opt_GfxAddrLo
        sta VRAM_Buffer+1,x
        lda Opt_GfxAddrHi       ; set ppu addr hi
        sta VRAM_Buffer,x
        txa                     ; adjust buffer offset
        clc
        adc VRAM_Buffer+2,x
        adc #3
        sta VRAM_Buffer_Offset
        ldy #Opt_MemoryAddrOffset ; get pointer to memory addr
        lda (Opt_SelStruct),y
        sta Opt_SelMemoryLo
        iny
        lda (Opt_SelStruct),y
        sta Opt_SelMemoryHi
        ldy #0                  ; fetch correct text pointer
        lda (Opt_SelMemory),y
        asl
        clc
        adc #Opt_TextAddrOffset
        tay
        lda (Opt_SelStruct),y
        sta Opt_GfxAddrLo
        iny
        lda (Opt_SelStruct),y
        sta Opt_GfxAddrHi
        lda VRAM_Buffer+2,x     ; prep for loop
        tay
        ldx VRAM_Buffer_Offset
        dex
        dey
Opt_WriteText:
        lda (Opt_GfxAddr),y     ; write option text
        sta VRAM_Buffer,x
        dex
        dey
        bpl Opt_WriteText
        rts

Opt_CalcGfxAddr:
        ldx #Opt_GfxAddr        ; mult index by 32
        ldy #5
        jsr MultByPow2
        lda Opt_GfxAddrLo
        clc
        adc #$01
        sta Opt_GfxAddrLo
        lda Opt_GfxAddrHi
        adc #$20
        sta Opt_GfxAddrHi
Opt_AddrRangeChk:
        cmp #$23
        bcc Opt_ReturnGfxAddr   ; addr in range
        bne Opt_SubFromAddr     ; addr outside range
        lda Opt_GfxAddrLo
        cmp #$c0
        bcc Opt_ReturnGfxAddr   ; addr in range
Opt_SubFromAddr:
        lda Opt_GfxAddrLo       ; keep addr in range
        sbc #$c0
        sta Opt_GfxAddrLo
        lda Opt_GfxAddrHi
        sbc #$03
        sta Opt_GfxAddrHi
        bne Opt_AddrRangeChk
Opt_ReturnGfxAddr:
        rts

Opt_Init:
        lda #0
        sta Opt_RowIndex        ; init opt index
        sta Opt_SelIndex        ; init sel index
        jmp NextTask            ; next task

Opt_Prep:
        lda Opt_RowIndex
        cmp #Opt_VisibleRows
        bcs Opt_Prep_Done
        jsr Opt_QueueRowGfx             ; draw one row
        inc Opt_RowIndex
        lda Opt_RowIndex                ; bail if all possible rows drawn
        cmp #Opt_GfxTableEnd-Opt_GfxTable
        bcs Opt_Prep_Done
        rts
Opt_Prep_Done:
        ldx #1                          ; draw text box
        ldy #Opt_VisibleRows
        lda #28
        sta $00
        lda #26-Opt_VisibleRows
        sta $01
        lda #1
        sta $06
        jsr DrawArbitraryTextbox
        lda #0
        sta Opt_TopRow                  ; set top row
        sta Opt_TargetRow               ; set target row
        sta Mirror_PPU_SCROLL1          ; set scroll
        sta Mirror_PPU_SCROLL2
        sta DisableScreenFlag           ; enable rendering
        sta Opt_ScrollType              ; disable scrolling
        lda #$00                        ; set irq select
        sta IRQSelect
.ifdef PAL
        lda #$af                        ;set irq timer value
        sta IRQTimer_Low
        lda #$5f
        sta IRQTimer_High
.else
        lda #$e0                        ;set irq timer value
        sta IRQTimer_Low
        lda #$4f
        sta IRQTimer_High
.endif
        inc IRQUpdateFlag
        lda #$1f
        sta Opt_CursorY                 ; set cursor Y position
        inc OperMode_Task               ; next task
        rts

Opt_SelTable:
        .word Opt_SelDifficulty         ; difficulty
        .word Opt_SelMarioPalette       ; mario palette
        .word Opt_SelLuigiPalette       ; luigi palette
        .word Opt_SelLuigiPhysics       ; luigi physics
        .word Opt_SelSpinyEggBehavior   ; spiny egg behavior
        .word Opt_SelWarpZoneScroll     ; warp zone scroll
        .word Opt_SelTimerSpeed         ; timer speed
        .word Opt_SelCoinBonusSetting   ; coin bonus
        .word Opt_SelFontSelection      ; font selection
        .word Opt_SelTilesetSelection   ; tileset selection
        .word Opt_SelAnimatedTiles      ; animated tiles
Opt_SelTableEnd:

Opt_CursorRowOffset = 0
Opt_MemoryAddrOffset = 1
Opt_TextRowOffset = 3
Opt_TextLengthOffset = 4
Opt_OptionCountOffset = 5
Opt_TextAddrOffset = 6

Opt_SelDifficulty:
        .byte 4                         ; cursor row
        .word DifficultyFlag            ; memory addr
        .byte 4                         ; text row
        .byte 6                         ; text length
        .byte 3                         ; option count
        .word Opt_TxtDifficulty0        ; text addr #0
        .word Opt_TxtDifficulty1        ; text addr #1
        .word Opt_TxtDifficulty2        ; text addr #2
Opt_TxtDifficulty0:
        .byte "..EASY"
Opt_TxtDifficulty1:
        .byte "NORMAL"
Opt_TxtDifficulty2:
        .byte "..HARD"

Opt_SelMarioPalette:
        .byte 6                         ; cursor row
        .word MarioPalette              ; memory addr
        .byte 6                         ; text row
        .byte 11                        ; text length
        .byte 3                         ; option count
        .word Opt_TxtMarioPalette0      ; text addr #0
        .word Opt_TxtMarioPalette1      ; text addr #1
        .word Opt_TxtMarioPalette2      ; text addr #2
Opt_TxtMarioPalette0:
        .byte "...ORIGINAL"
Opt_TxtMarioPalette1:
        .byte "EARLY PROTO"
Opt_TxtMarioPalette2:
        .byte ".LATE PROTO"

Opt_SelLuigiPalette:
        .byte 8                         ; cursor row
        .word LuigiPalette              ; memory addr
        .byte 8                         ; text row
        .byte 11                        ; text length
        .byte 4                         ; option count
        .word Opt_TxtLuigiPalette0      ; text addr #0
        .word Opt_TxtLuigiPalette1      ; text addr #1
        .word Opt_TxtLuigiPalette2      ; text addr #2
        .word Opt_TxtLuigiPalette3      ; text addr #3
Opt_TxtLuigiPalette0:
        .byte "...ORIGINAL"
Opt_TxtLuigiPalette1:
        .byte "DISK WRITER"
Opt_TxtLuigiPalette2:
        .byte ".SMB DELUXE"
Opt_TxtLuigiPalette3:
        .byte ".......SMM2"

Opt_SelLuigiPhysics:
        .byte 10                        ; cursor row
        .word LuigiPhysics              ; memory addr
        .byte 10                        ; text row
        .byte 9                         ; text length
        .byte 2                         ; option count
        .word Opt_TxtLuigiPhysics0      ; text addr #0
        .word Opt_TxtLuigiPhysics1      ; text addr #1
Opt_TxtLuigiPhysics0:
        .byte ".ORIGINAL"
Opt_TxtLuigiPhysics1:
        .byte "ALL-STARS"

Opt_SelSpinyEggBehavior:
        .byte 12                        ; cursor row
        .word SpinyEggBehavior          ; memory addr
        .byte 13                        ; text row
        .byte 8                         ; text length
        .byte 2                         ; option count
        .word Opt_TxtSpinyEggBehavior0  ; text addr #0
        .word Opt_TxtSpinyEggBehavior1  ; text addr #1
Opt_TxtSpinyEggBehavior0:
        .byte "ORIGINAL"
Opt_TxtSpinyEggBehavior1:
        .byte "RESTORED"

Opt_SelWarpZoneScroll:
        .byte 15                        ; cursor row
        .word WarpZoneScroll            ; memory addr
        .byte 15                        ; text row
        .byte 8                         ; text length
        .byte 2                         ; option count
        .word Opt_TxtWarpZoneScroll0    ; text addr #0
        .word Opt_TxtWarpZoneScroll1    ; text addr #1
Opt_TxtWarpZoneScroll0:
        .byte "ORIGINAL"
Opt_TxtWarpZoneScroll1:
        .byte "RESTORED"

Opt_SelTimerSpeed:
        .byte 17                        ; cursor row
        .word CountdownSpeed            ; memory addr
        .byte 17                        ; text row
        .byte 8                         ; text length
.ifdef PAL
        .byte 1                         ; option count
        .word Opt_TxtTimerSpeed0        ; text addr #0
.else
        .byte 4                         ; option count
        .word Opt_TxtTimerSpeed0        ; text addr #0
        .word Opt_TxtTimerSpeed1        ; text addr #1
        .word Opt_TxtTimerSpeed2        ; text addr #2
        .word Opt_TxtTimerSpeed3        ; text addr #4
.endif
Opt_TxtTimerSpeed0:
        .byte "ORIGINAL"
Opt_TxtTimerSpeed1:
        .byte ".VS.SLOW"
Opt_TxtTimerSpeed2:
        .byte ".VS.FAST"
Opt_TxtTimerSpeed3:
        .byte "ALT.FAST"

Opt_SelCoinBonusSetting:
        .byte 19                        ; cursor row
        .word CoinBonusSetting          ; memory addr
        .byte 19                        ; text row
        .byte 9                         ; text length
        .byte 4                         ; option count
        .word Opt_SelCoinBonusSetting0  ; text addr #0
        .word Opt_SelCoinBonusSetting1  ; text addr #1
        .word Opt_SelCoinBonusSetting2  ; text addr #2
        .word Opt_SelCoinBonusSetting3  ; text addr #3
Opt_SelCoinBonusSetting0:
        .byte "100 COINS"
Opt_SelCoinBonusSetting1:
        .byte "150 COINS"
Opt_SelCoinBonusSetting2:
        .byte "200 COINS"
Opt_SelCoinBonusSetting3:
        .byte "250 COINS"
		
Opt_SelFontSelection:
        .byte 21                        ; cursor row
        .word FontSelection             ; memory addr
        .byte 21                        ; text row
        .byte 8                         ; text length
        .byte 3                         ; option count
        .word Opt_TxtFontSelection0     ; text addr #0
        .word Opt_TxtFontSelection1     ; text addr #1
        .word Opt_TxtFontSelection2     ; text addr #2
Opt_TxtFontSelection0:
        .byte "PER GAME"
Opt_TxtFontSelection1:
        .byte ".MARIO 1"
Opt_TxtFontSelection2:
        .byte ".MARIO 2"

Opt_SelTilesetSelection:
        .byte 23                        ; cursor row
        .word TilesetSelection          ; memory addr
        .byte 24                        ; text row
        .byte 8                         ; text length
        .byte 4                         ; option count
        .word Opt_TxtTilesetSelection0  ; text addr #0
        .word Opt_TxtTilesetSelection1  ; text addr #1
        .word Opt_TxtTilesetSelection2  ; text addr #2
        .word Opt_TxtTilesetSelection3  ; text addr #3
Opt_TxtTilesetSelection0:
        .byte "PER GAME"
Opt_TxtTilesetSelection1:
        .byte ".MARIO 1"
Opt_TxtTilesetSelection2:
        .byte ".MARIO 2"
Opt_TxtTilesetSelection3:
        .byte "..NIPPON"

Opt_SelAnimatedTiles:
        .byte 26                        ; cursor row
        .word AnimatedTiles             ; memory addr
        .byte 26                        ; text row
        .byte 3                         ; text length
        .byte 2                         ; option count
        .word Opt_TxtAnimatedTiles0     ; text addr #0
        .word Opt_TxtAnimatedTiles1     ; text addr #1
Opt_TxtAnimatedTiles0:
        .byte "OFF"
Opt_TxtAnimatedTiles1:
        .byte ".ON"

Opt_Run:
        ; cursor movement
        ldy Opt_ScrollType      ; prevent cursor movement if scrolling
        beq Opt_MoveCursor
        jmp Opt_ChkScroll

Opt_MoveCursor:
        lda #<Opt_SelIndex      ; change selection
        sta $00
        lda #>Opt_SelIndex
        sta $01
        lda #(Opt_SelTableEnd-Opt_SelTable)/2
        jsr MenuSelectionLogic
        
        ; cursor rendering
        lda Opt_SelIndex        ; update target row
        asl
        tay
        lda Opt_SelTable,y
        sta Opt_SelStructLo
        lda Opt_SelTable+1,y
        sta Opt_SelStructHi
        ldy #Opt_CursorRowOffset
        lda (Opt_SelStruct),y
        sta Opt_TargetRow
        sec
        sbc Opt_TopRow          ; set cursor Y position
        asl
        asl
        asl
        sec
        sbc #1
        sta Sprite_Data
        lda #SPR_LIFT           ; set other cursor data
        sta Sprite_Data+1
        lda #$02
        sta Sprite_Data+2
        lda #$0f
        sta Sprite_Data+3

        ; change option if necessary
        txa                             ; if moved up/down menu, handle scrolling
        bne Opt_ChkScroll
        bit PressedJoypadBits
        bvs Opt_ExitMenu                ; if B pressed, exit menu
        ldy #Opt_MemoryAddrOffset       ; get memory addr
        lda (Opt_SelStruct),y
        sta Opt_SelMemoryLo
        iny
        lda (Opt_SelStruct),y
        sta Opt_SelMemoryHi
        ldy #Opt_OptionCountOffset      ; get option count
        lda (Opt_SelStruct),y
        sta Opt_OptionCount
        ldx #0
        lda (Opt_SelMemory,x)
        tax
        lda PressedJoypadBits           ; check for left or right press
        tay
        and #Right_Dir
        bne NextOption
        tya
        and #Left_Dir
        beq Opt_ChkScroll
        dex                             ; previous option
        bpl Opt_UpdateMemory
        ldx Opt_OptionCount
        dex
        bpl Opt_UpdateMemory
NextOption:
        inx                             ; next option
        cpx Opt_OptionCount
        bcc Opt_UpdateMemory
        ldx #0
Opt_UpdateMemory:
        txa
        ldx #0
        sta (Opt_SelMemory,x)
        lda Opt_SelIndex                ; redraw option text
        jmp Opt_QueueText
Opt_ExitMenu:
        lda #1
        sta OperMode
        lda #0
        sta OperMode_Task
        sta IRQUpdateFlag
        sta ScreenEdge_PageLoc
        sta ContinueMenuSelect
        inc DisableScreenFlag
        rts

Opt_ChkScroll:
        ; camera movement
        lda Opt_ScrollType      ; check scroll type
        beq Opt_CheckDist
        bpl Opt_ScrollUp
        lda Mirror_PPU_SCROLL2  ; scroll 2 pixels downwards
        clc
        adc #2
        sta Mirror_PPU_SCROLL2
        cmp #240
        bcc :+
        lda #0
:       and #%00000111          ; check to stop if Y scroll div 8
        beq Opt_CheckDist
        rts
Opt_ScrollUp:
        lda Mirror_PPU_SCROLL2  ; scroll 2 pixels upwards
        sec
        sbc #2
        cmp #240
        bcc :+
        lda #238
:       sta Mirror_PPU_SCROLL2
        and #%00000111          ; check to stop if Y scroll div 8
        beq Opt_CheckDist
        rts
Opt_CheckDist:
        lda Opt_TargetRow       ; get dist from target to top
        sec
        sbc Opt_TopRow
        cmp #9                  ; scroll up if less than 9 rows or past top
        bmi CloseDist
        cmp #13                 ; scroll down if greater than 12 rows
        bcs FarDist
Opt_DisableScroll:
        lda #0
        sta Opt_ScrollType
        rts
CloseDist:
        lda Opt_TopRow          ; can't scroll if row 0 is top
        beq Opt_DisableScroll
        lda #1
        sta Opt_ScrollType
        lda #$f8                 ; hide cursor
        sta Sprite_Data
        dec Opt_TopRow
        lda Opt_TopRow
        jmp Opt_QueueRowGfx
FarDist:
        lda Opt_TopRow           ; can't scroll if hit bottom row
        cmp #((Opt_GfxTableEnd-Opt_GfxTable)/2)-Opt_VisibleRows
        bcs Opt_DisableScroll
        lda #255
        sta Opt_ScrollType
        lda #$f8                 ; hide cursor
        sta Sprite_Data
        lda Opt_TopRow
        clc
        adc #Opt_VisibleRows
        inc Opt_TopRow
        jmp Opt_QueueRowGfx

;-------------------------------------------------------------------------------------
IGTOptions:
.ifdef PAL
      .byte 20, 20, 20, 20 ;gonna put here in case of anyone trying to use NTSC SRAM data on PAL
.else
      .byte 24, 20, 17, 13
.endif

UpdateIGT:
		ldy CountdownSpeed
		lda IGTOptions,y
		sta GameTimerSpeedData
		rts
		
Palette3Packet:
        .byte $3f, $0d, 1, $27

Palette3Colors:
        .byte $27, $27, $27, $17, $07, $17

ChangePalette:
        lda FrameCounter
        and #%00000111
        bne :+
        ldy #$00
        ldx VRAM_Buffer_Offset
        stx $00
WritePalette3Packet:
        lda Palette3Packet,y
        sta VRAM_Buffer,x
        inx
        iny
        cpy #$04
        bcc WritePalette3Packet
        lda #$00
        sta VRAM_Buffer,x
        stx VRAM_Buffer_Offset
        inc ColorRotateOffset
        lda ColorRotateOffset
        cmp #$06
        bcc Palette3InRange
        lda #$00
Palette3InRange:
        sta ColorRotateOffset
        tay
        ldx $00
        lda Palette3Colors,y
        sta VRAM_Buffer+3,x
:       rts

;-------------------------------------------------------------------------------------
; HELPER FUNCTIONS

; A: multiplicand to be multiplied by 2^Y
; X: location of 16-bit product in zero page
; Y; exponent of multiplier 2^Y
MultByPow2:
    sta $00,x
    lda #$00
    sta $01,x
:   asl $00,x
    rol $01,x
    dey
    bne :-
    rts

BaseTextbox:
; top left corner
        .byte $20,$00,$01,BG_BORDER
; top border
        .byte $20,$01,$40,BG_BORDER+1
; top right corner
        .byte $20,$01,$01,BG_BORDER+2
; left border
        .byte $20,$20,$c0,BG_BORDER+3
; right border
        .byte $20,$21,$c0,BG_BORDER+3
; bottom left corner
        .byte $20,$20,$01,BG_BORDER+4
; bottom border
        .byte $20,$21,$40,BG_BORDER+1
; bottom right corner
        .byte $20,$21,$01,BG_BORDER+5

NametableAddrHi:
        .byte $20
        .byte $24

; X = top left corner X location
; Y = top left corner Y location
; $00 = internal width
; $01 = internal height
; $06 = nametable
DrawArbitraryTextbox:
        ; get base NT location in $02-$03
        txa
        pha
        ldx #$02
        tya
        ldy #5
        jsr MultByPow2
        pla
        ldy $06
        clc
        adc $02
        sta $02
        lda NametableAddrHi,y
        adc $03
        sta $03
        ; write base textbox packet to VRAM buffer
        ldy #0
        ldx VRAM_Buffer_Offset
        txa
        pha
:       lda BaseTextbox,y
        sta VRAM_Buffer,x
        inx
        iny
        cpy #32
        bcc :-
        stx VRAM_Buffer_Offset
        pla
        tax
        ; set border lengths
        lda $00
        clc
        adc #$40
        sta VRAM_Buffer+6,x
        sta VRAM_Buffer+26,x
        lda $01
        clc
        adc #$c0
        sta VRAM_Buffer+14,x
        sta VRAM_Buffer+18,x
        ; adjust width/height for later math
        inc $00
        inc $01
        txa
        pha
        ldx #$04
        lda $01
        ldy #5
        jsr MultByPow2
        pla
        tax
        ; set top left corner and top border
        lda $02
        sta VRAM_Buffer+1,x
        clc
        adc #$01
        sta VRAM_Buffer+5,x
        lda $03
        sta VRAM_Buffer,x
        adc #$00
        sta VRAM_Buffer+4,x
        ; set top right corner
        lda $02
        clc
        adc $00
        sta VRAM_Buffer+9,x
        lda $03
        adc #$00
        sta VRAM_Buffer+8,x
        ; set left border
        lda $02
        clc
        adc #$20
        sta VRAM_Buffer+13,x
        lda $03
        adc #$00
        sta VRAM_Buffer+12,x
        ; set right border
        lda VRAM_Buffer+9,x
        clc
        adc #$20
        sta VRAM_Buffer+17,x
        lda VRAM_Buffer+8,x
        adc #$00
        sta VRAM_Buffer+16,x
        ; set bottom left corner
        lda VRAM_Buffer+1,x
        clc
        adc $04
        sta VRAM_Buffer+21,x
        lda VRAM_Buffer,x
        adc $05
        sta VRAM_Buffer+20,x
        ; set bottom border
        lda VRAM_Buffer+5,x
        clc
        adc $04
        sta VRAM_Buffer+25,x
        lda VRAM_Buffer+4,x
        adc $05
        sta VRAM_Buffer+24,x
        ; set bottom right corner
        lda VRAM_Buffer+9,x
        clc
        adc $04
        sta VRAM_Buffer+29,x
        lda VRAM_Buffer+8,x
        adc $05
        sta VRAM_Buffer+28,x
        rts

;-------------------------------------------------------------------------------------

Sel_LoadIntoGame:
        lda ContinueMenuSelect
        sta CurrentGame
        jsr CopyFrictionData
        jsr CopyTotalCoinBonus
        jsr CopyPaletteData
        jsr CopyDemoData
        jsr CopyTopScoreDisplay
        jsr CopyGameParameters
		jsr UpdateIGT
        jsr famistudio_music_stop
        jsr famistudio_update
        jmp BootIntoGame

CopyTopScoreDisplay:
            lda CurrentGame          ;multiply game index by six for correct
            asl                      ;index into top score table
            sta $00
            asl
            clc
            adc $00
            tax
            ldy #0
LdTopScore: lda SavedTopScore,x      ;restore previously saved top score
            sta TopScoreDisplay,y
            inx
            iny
            cpy #6
            bcc LdTopScore
            rts

CopyDemoData:
		lda CurrentGame
		cmp #$02
		beq isSMB2		
isSMB1orComp:
		ldx #DemoTimingDataEnd-DemoTimingData
:		lda DemoTimingData_SMB1,x
		sta DemoTimingData,x
		dex 
		bpl :-	
		ldx #DemoActionDataEnd-DemoActionData
:		lda DemoActionData_SMB1,x
		sta DemoActionData,x
		dex 
		bpl :-
		rts
isSMB2:
		ldx #DemoTimingDataEnd-DemoTimingData
:		lda DemoTimingData_SMB2,x
		sta DemoTimingData,x
		dex 
		bpl :-	
		ldx #DemoActionDataEnd-DemoActionData
:		lda DemoActionData_SMB2,x
		sta DemoActionData,x
		dex 
		bpl :-
		rts

CopyFrictionData:
        lda LuigiPhysics
        beq PatchPhysics_FDS
        ldx #$02
PatchPhysics_SNES:
        lda LuigiFrictionData_SNES,x
        sta LuigiFrictionData,x
        dex
        bpl PatchPhysics_SNES
        rts
PatchPhysics_FDS:
        ldx #$02
FDSLoop:
        lda LuigiFrictionData_FDS,x
        sta LuigiFrictionData,x
        dex
        bpl FDSLoop
        rts
        
CopyPaletteData:
        ldy MarioPalette
        lda MarioPaletteOffsets,y
        tay
        ldx #$03
CopyMarioPalette:
        lda MarioPaletteData,y   ;overwrite palette with the appropriate one
        sta PlayerColors,x
        dey
        dex
        bpl CopyMarioPalette

CopyLuigiPaletteData:
        ldy LuigiPalette
        lda LuigiPaletteOffsets,y
        tay
        ldx #$03
CopyLuigiPalette:
        lda LuigiPaletteData,y   ;overwrite palette with the appropriate one
        sta PlayerColors+4,x
        dey
        dex
        bpl CopyLuigiPalette

CopyFireMarioPaletteData:
        ldy MarioPalette
        lda FireMarioPaletteOffsets,y
        tay
        ldx #$03
CopyFireMarioPalette:
        lda FireMarioPaletteData,y   ;overwrite palette with the appropriate one
        sta PlayerFireColors,x
        dey
        dex
        bpl CopyFireMarioPalette
        
CopyFireLuigiPaletteData:
        ldy LuigiPalette
        lda FireLuigiPaletteOffsets,y
        tay
        ldx #$03
CopyFireLuigiPalette:
        lda FireLuigiPaletteData,y   ;overwrite palette with the appropriate one
        sta PlayerFireColors+4,x
        dey
        dex
        bpl CopyFireLuigiPalette
        rts

CopyTotalCoinBonus:
	ldx CoinBonusSetting         ;set coins required for extra life
	lda CoinBonusAmount,x
	sta CoinBonusTotal
	rts

CoinBonusAmount:
      .byte 100, 150, 200, 250
	  
LuigiFrictionData_SNES:
.ifdef PAL
      .byte $c0, $00, $80                     ;PAL diff: Faster acceleration to compensate FPS difference
.else
      .byte $e4, $98, $d0
.endif

LuigiFrictionData_FDS:
.ifdef PAL
      .byte $00, $00, $00                     ;PAL diff: Faster acceleration to compensate FPS difference
.else
      .byte $b4, $68, $a0
.endif

MarioPaletteOffsets:
      .byte $03, $07, $0B      ;note that offsets point to last byte
 
LuigiPaletteOffsets:
      .byte $03, $07, $0B, $03 ;note that offsets point to last byte

FireMarioPaletteOffsets:
      .byte $03, $07, $03      ;note that offsets point to last byte

FireLuigiPaletteOffsets:
      .byte $03, $07, $0B, $0F ;note that offsets point to last byte

MarioPaletteData:
      .byte $22, $16, $27, $18 ;mario's normal colors
      .byte $22, $16, $35, $02 ;mario's first prototype colors
      .byte $22, $16, $27, $11 ;mario's second prototype colors
      
LuigiPaletteData:
      .byte $22, $30, $27, $19 ;luigi's normal colors
      .byte $22, $1b, $36, $18 ;luigi's disk writer colors
      .byte $22, $1a, $27, $18 ;luigi's smbdx colors
      
FireMarioPaletteData:
      .byte $22, $37, $27, $16 ;mario's colors after grabbing fire flower
      .byte $22, $27, $36, $16 ;custom fire palette to accompany prototype colors
      
FireLuigiPaletteData:
      .byte $22, $37, $27, $16 ;mario's colors after grabbing fire flower
      .byte $22, $27, $36, $16 ;custom fire palette to accompany prototype colors
      .byte $22, $30, $27, $19 ;luigi's smbdx colors after grabbing fire flower
      .byte $22, $29, $27, $16 ;luigi's smm2 colors after grabbing fire flower
	  
DemoActionData_SMB1:
      .byte $01, $80, $02, $81, $41, $80, $01
      .byte $42, $c2, $02, $80, $41, $c1, $41, $c1
      .byte $01, $c1, $01, $02, $80, $00

DemoTimingData_SMB1:
      .byte $9b, $10, $20, $09, $34, $20, $24
      .byte $15, $5a, $10, $20, $28, $30, $20, $18
      .byte $50, $20, $30, $40, $03, $7f, $00
	  
DemoActionData_SMB2:
      .byte $01, $81, $01, $81, $01, $81, $02, $01
      .byte $81, $00, $81, $00, $80, $01, $81, $01
      .byte $00, $00, $00, $00, $00

DemoTimingData_SMB2:
.ifdef PAL
      .byte $90, $10, $10, $10, $18, $10, $1c, $05 ;PAL diff: Demo timing decreased to compensate FPS difference
.else
      .byte $b0, $10, $10, $10, $28, $10, $28, $06
.endif
      .byte $10, $10, $0c, $80, $10, $28, $08, $90
      .byte $ff, $00, $00, $00, $00, $00
  
DifficultyPresets:  
EasyPreset:
      .byte $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $01
NormalPreset:
      .byte $01, $00, $00, $01, $00, $00, $00, $00, $00, $00, $01
HardPreset:
      .byte $02, $00, $00, $00, $00, $00, $01, $02, $00, $00, $01
ExpertPreset:
      .byte $02, $00, $00, $00, $01, $01, $02, $03, $00, $00, $01

;-------------------------------------------------------------------------------------

CopyGameParameters:
        ; copy status bar nametable offsets and lengths
        ldy #11
@CopyStatusBarData:
        lda StatusBarData,y
        sta WRAM_StatusBarData,y
        dey
        bpl @CopyStatusBarData
        ; move top score display down for complete mode
        lda CurrentGame
        cmp #GAME_COMPLETE
        bne @SetCoinTallyLength
        lda #$23
        sta WRAM_StatusBarData
        lda #$0f
        sta WRAM_StatusBarData+1
@SetCoinTallyLength:
        ; if more than 100 coins needed for extra life,
        ; make coin tally display three digits
        lda CoinBonusTotal
        cmp #101
        bcc @CopyBounceHeights
        lda #$03
        sta WRAM_StatusBarData+8
@CopyBounceHeights:
        ; copy bounce heights
        lda CurrentGame
        asl
        adc CurrentGame
        tay
        lda BounceHeights,y
        sta WRAM_BounceHeights
        lda BounceHeights+1,y
        sta WRAM_BounceHeights+1
        lda BounceHeights+2,y
        sta WRAM_BounceHeights+2
@Done:
        rts

StatusBarData:
      .byte $22, $ef, $06 ; top score display on title screen
      .byte $20, $62, $06 ; player score
      .byte $20, $6d, $02 ; coin tally
      .byte $20, $7a, $03 ; game timer

BounceHeights:
    .byte $fa, $fa, $f8 ; complete mode stomp heights
    .byte $fd, $fc, $fc ; SMB1 stomp heights
    .byte $fa, $fa, $f8 ; SMB2 stomp heights
    .byte $fd, $fc, $fc ; VSSMB stomp heights
    .byte $fa, $fa, $f8 ; ANNSMB stomp heights

;-------------------------------------------------------------------------------------

.include "famistudio_ca65.s"
.include "music/menu.s"