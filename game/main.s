; ============================================================================
; TOWER OF CARDS - a deckbuilding roguelike for the NExyS NES (mapper 0, CHR RAM)
;
; Climb 12 floors of a tower, then fight the dragon at the top. Each floor you
; pick the next room on the map: fights, elites, rest sites, shops, treasure.
; Fights are played with a deck of cards: 3 energy a turn, 5 cards drawn,
; the enemy shows what it will do next.
;
; Controls: D-pad move, A choose / play card, B end turn / back,
;           SELECT on the map shows your deck, START on the title.
;
; Build: python3 game/build.py   (writes game/build/*.s, then assembles this)
; Uses official opcodes only and no APU (NExyS has none mapped).
; ============================================================================

.include "build/consts.s"

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
OAMDMA    = $4014
JOY1      = $4016

BTN_A     = $80
BTN_B     = $40
BTN_SEL   = $20
BTN_START = $10
BTN_UP    = $08
BTN_DOWN  = $04
BTN_LEFT  = $02
BTN_RIGHT = $01

; map node types
N_FIGHT = 1
N_ELITE = 2
N_REST  = 3
N_SHOP  = 4
N_CHEST = 5
N_BOSS  = 6
FLOORS  = 12              ; normal floors; the boss is floor 13

; relic bits
R_RING    = $01
R_VIAL    = $02
R_OAK     = $04
R_COIN    = $08
R_HEART   = $10
R_LANTERN = $20
R_SATCHEL = $40
R_HORN    = $80

; card specials (see build.py SPECIALS)
SP_BODYSLAM = 1
SP_ENTRENCH = 2
SP_ANGER    = 3
SP_METAL    = 4
SP_FURY     = 5
SP_FORTRESS = 6

DECK_MAX  = 40
PILE_MAX  = 48
HAND_MAX  = 7
HAND_ROW  = 14            ; first hand row; each card takes 2 rows
START_HP  = 70

OAM     = $0200
VBUF    = $0300           ; VRAM update queue: [hi, lo, len, data...]...
VB_MAX  = 80              ; bytes the NMI may copy in one vblank
LINEBUF = $0380           ; 32 byte text line being built
ATTRBUF = $03A0           ; 64 byte copy of the attribute table

; ---------------------------------------------------------------- zero page
.enum $0000
nmi_count:  .res 1
vb_ready:   .res 1
vb_len:     .res 1
render_on:  .res 1
ppu_ctrl:   .res 1
ppu_mask:   .res 1
pad:        .res 1
pad_old:    .res 1
pad_new:    .res 1
rng:        .res 2
ptr0:       .res 2
ptr1:       .res 2
vaddr:      .res 2
tmp0:       .res 1
tmp1:       .res 1
tmp2:       .res 1
tmp3:       .res 1
tmp4:       .res 1
tmp5:       .res 1
tmp6:       .res 1
tmp7:       .res 1
mula:       .res 1
mulb:       .res 1
lb_pos:     .res 1
cursor:     .res 1
menu_n:     .res 1
menu_cancel: .res 1
sel:        .res 1
cur_card:   .res 1
hits:       .res 1
iw:         .res 1
dc_row:     .res 1
dc_card:    .res 1
ar_x:       .res 1
ar_y:       .res 1
ar_x0:      .res 1
ar_x1:      .res 1
ar_y1:      .res 1
ar_pal:     .res 1
loop_i:     .res 1
loop_j:     .res 1
.ende

; ---------------------------------------------------------------- game state
.enum $0400
p_hp:       .res 1
p_maxhp:    .res 1
gold:       .res 1
floor:      .res 1        ; floors cleared (0..13)
lane:       .res 1
relics:     .res 1
deck_n:     .res 1
deck:       .res DECK_MAX
map:        .res FLOORS*4
node_type:  .res 1
; combat
e_id:       .res 1
e_hp:       .res 1
e_maxhp:    .res 1
e_block:    .res 1
e_str:      .res 1
e_weak:     .res 1
e_vuln:     .res 1
e_movei:    .res 1
e_move:     .res 1
p_block:    .res 1
p_str:      .res 1
p_weak:     .res 1
p_vuln:     .res 1
energy:     .res 1
p_metal:    .res 1
p_fury:     .res 1
p_fort:     .res 1
turn:       .res 1
e_flash:    .res 1
p_flash:    .res 1
msg_timer:  .res 1
draw_n:     .res 1
drawp:      .res PILE_MAX
disc_n:     .res 1
discp:      .res PILE_MAX
hand_n:     .res 1
hand:       .res 8
; menus
choice:     .res 3
price:      .res 3
sold:       .res 3
removed:    .res 1
reward_relic: .res 1
gold_gain:  .res 1
page:       .res 1
deck_mode:  .res 1
.ende

; ============================================================================
.org $8000

; ---------------------------------------------------------------- reset
reset:
    sei
    cld
    ldx #$FF
    txs
    inx
    stx PPUCTRL
    stx PPUMASK
    bit PPUSTATUS
@vbl1:
    bit PPUSTATUS
    bpl @vbl1
    lda #0
    tax
@clr:
    sta $00,x
    sta $0100,x
    sta $0300,x
    sta $0400,x
    sta $0500,x
    sta $0600,x
    sta $0700,x
    inx
    bne @clr
    lda #$FF
@hide:
    sta OAM,x
    inx
    bne @hide
@vbl2:
    bit PPUSTATUS
    bpl @vbl2
    lda #$E1
    sta rng
    lda #$AC
    sta rng+1
    ; tiles $00-$6F: base set and the player
    lda #<base_chr
    sta ptr0
    lda #>base_chr
    sta ptr0+1
    lda #0
    sta PPUADDR
    sta PPUADDR
    ldx #BASE_TILES
    jsr upload_tiles
    lda #<player_chr
    sta ptr0
    lda #>player_chr
    sta ptr0+1
    ldx #PLAYER_NTILES
    jsr upload_tiles
    lda #$80
    sta ppu_ctrl
    sta PPUCTRL
    jmp main

; ---------------------------------------------------------------- NMI
nmi:
    pha
    txa
    pha
    tya
    pha
    lda render_on
    beq @skip
    lda #0
    sta OAMADDR
    lda #>OAM
    sta OAMDMA
    lda vb_ready
    beq @noflush
    jsr vb_flush
    lda #0
    sta vb_ready
@noflush:
    lda ppu_ctrl
    sta PPUCTRL
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    lda ppu_mask
    sta PPUMASK
@skip:
    inc nmi_count
    pla
    tay
    pla
    tax
    pla
irq:
    rti

; ============================================================================
; PPU helpers
; ============================================================================

; Copy the queue to VRAM. Only in vblank or with rendering off.
vb_flush:
    ldx #0
@ent:
    cpx vb_len
    bcs @done
    lda VBUF,x
    sta PPUADDR
    lda VBUF+1,x
    sta PPUADDR
    ldy VBUF+2,x
    inx
    inx
    inx
@b:
    lda VBUF,x
    sta PPUDATA
    inx
    dey
    bne @b
    beq @ent
@done:
    lda #0
    sta vb_len
    rts

; Wait for the next NMI; the queue goes out in that vblank. Clobbers A X Y.
wait_frame:
    lda render_on
    bne @on
    jsr vb_flush
@on:
    lda #1
    sta vb_ready
    lda nmi_count
@w:
    cmp nmi_count
    beq @w
    jmp rand                 ; keep the generator moving

next_frame:
    jsr wait_frame
; read controller 1 into pad, new presses into pad_new (A=$80 ... Right=$01)
read_pad:
    lda pad
    sta pad_old
    lda #1
    sta JOY1
    sta pad
    lda #0
    sta JOY1
@l:
    lda JOY1
    lsr a
    rol pad
    bcc @l
    lda pad_old
    eor #$FF
    and pad
    sta pad_new
    rts

; Start a queue entry at vaddr with A data bytes (1..VB_MAX-3).
; Returns X = where the data goes; finish with vb_close. Clobbers tmp7.
vb_open:
    sta tmp7
    clc
    adc vb_len
    adc #3
    cmp #VB_MAX+1
    bcc @ok
    lda render_on
    beq @direct
    jsr wait_frame
    jmp @ok
@direct:
    jsr vb_flush
@ok:
    ldx vb_len
    lda vaddr+1
    sta VBUF,x
    lda vaddr
    sta VBUF+1,x
    lda tmp7
    sta VBUF+2,x
    inx
    inx
    inx
    rts

vb_close:
    stx vb_len
    rts

; vaddr = nametable address of row A, column X
set_vaddr:
    pha
    lsr a
    lsr a
    lsr a
    ora #$20
    sta vaddr+1
    pla
    and #7
    asl a
    asl a
    asl a
    asl a
    asl a
    sta vaddr
    txa
    clc
    adc vaddr
    sta vaddr
    rts

; Copy X tiles from ptr0 to PPUDATA (rendering off, address already set).
upload_tiles:
    ldy #0
@t:
    lda #16
    sta tmp0
@b:
    lda (ptr0),y
    sta PPUDATA
    iny
    bne @nc
    inc ptr0+1
@nc:
    dec tmp0
    bne @b
    dex
    bne @t
    rts

screen_off:
    jsr wait_frame
    lda #0
    sta render_on
    sta PPUMASK
    rts

screen_on:
    jsr vb_flush
    lda #$1E
    sta ppu_mask
    lda #1
    sta render_on
    jmp wait_frame

; Rendering must be off. Blank nametable 0, attributes, sprites.
clear_screen:
    jsr vb_flush
    lda #$20
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #4
    ldy #0
@l:
    sta PPUDATA
    iny
    bne @l
    dex
    bne @l
    ldx #63
@a:
    sta ATTRBUF,x
    dex
    bpl @a
    lda #$FF
    ldx #0
@o:
    sta OAM,x
    inx
    bne @o
    lda #$80
    sta ppu_ctrl
    rts

; ptr0 -> 32 palette bytes
load_palette:
    lda #$3F
    sta vaddr+1
    lda #0
    sta vaddr
    lda #32
    jsr vb_open
    ldy #0
@l:
    lda (ptr0),y
    sta VBUF,x
    inx
    iny
    cpy #32
    bne @l
    jmp vb_close

load_main_palette:
    lda #<pal_main
    sta ptr0
    lda #>pal_main
    sta ptr0+1
    jmp load_palette

; Write the whole attribute copy.
attr_flush:
    lda #$23
    sta vaddr+1
    lda #$C0
    sta vaddr
    lda #64
    jsr vb_open
    ldy #0
@l:
    lda ATTRBUF,y
    sta VBUF,x
    inx
    iny
    cpy #64
    bne @l
    jmp vb_close

; Set the palette (A) of the 16x16 area holding tile column X, row Y.
attr_set:
    sta tmp4
    tya
    and #$1C
    asl a
    sta tmp5
    txa
    lsr a
    lsr a
    ora tmp5
    sta tmp5
    tya
    and #2
    asl a
    sta tmp6
    txa
    and #2
    ora tmp6
    tax
    lda #3
    sta tmp6
@sh:
    dex
    bmi @go
    asl tmp4
    asl tmp6
    jmp @sh
@go:
    ldx tmp5
    lda tmp6
    eor #$FF
    and ATTRBUF,x
    ora tmp4
    sta ATTRBUF,x
    rts

; Inline: .byte x0, y0, x1, y1, pal  - palette for tiles x0..x1-1, y0..y1-1
attr_box:
    pla
    sta ptr1
    pla
    sta ptr1+1
    ldy #1
    lda (ptr1),y
    sta ar_x0
    iny
    lda (ptr1),y
    sta ar_y
    iny
    lda (ptr1),y
    sta ar_x1
    iny
    lda (ptr1),y
    sta ar_y1
    iny
    lda (ptr1),y
    sta ar_pal
    lda ptr1
    clc
    adc #5
    tax
    lda ptr1+1
    adc #0
    pha
    txa
    pha
@row:
    lda ar_x0
    sta ar_x
@col:
    lda ar_pal
    ldx ar_x
    ldy ar_y
    jsr attr_set
    lda ar_x
    clc
    adc #2
    sta ar_x
    cmp ar_x1
    bcc @col
    lda ar_y
    clc
    adc #2
    sta ar_y
    cmp ar_y1
    bcc @row
    rts

; ============================================================================
; text
; ============================================================================

; Queue the zero terminated string at ptr0 for row tmp0, column tmp1.
; Returns Y = its length.
text_at:
    ldy #0
@len:
    lda (ptr0),y
    beq @got
    iny
    bne @len
@got:
    sty tmp2
    tya
    beq @ret
    lda tmp0
    ldx tmp1
    jsr set_vaddr
    lda tmp2
    jsr vb_open
    ldy #0
@cp:
    lda (ptr0),y
    sta VBUF,x
    inx
    iny
    cpy tmp2
    bne @cp
    jsr vb_close
@ret:
    ldy tmp2
    rts

; Inline text:  jsr print / .byte row, col, "TEXT", 0
print:
    pla
    sta ptr1
    pla
    sta ptr1+1
    ldy #1
    lda (ptr1),y
    sta tmp0
    iny
    lda (ptr1),y
    sta tmp1
    lda ptr1
    clc
    adc #3
    sta ptr0
    lda ptr1+1
    adc #0
    sta ptr0+1
    jsr text_at
    tya
    clc
    adc ptr0
    tax
    lda ptr0+1
    adc #0
    pha
    txa
    pha
    rts

; ---- line buffer: build a row of text, then lb_put it
lb_clear:
    lda #' '
    ldx #31
@l:
    sta LINEBUF,x
    dex
    bpl @l
    lda #0
    sta lb_pos
    rts

lb_ch:
    ldx lb_pos
    cpx #32
    bcs @full
    sta LINEBUF,x
    inc lb_pos
@full:
    rts

; append string X=lo Y=hi
lb_strxy:
    stx ptr0
    sty ptr0+1
; append string at ptr0
lb_str:
    ldy #0
@l:
    lda (ptr0),y
    beq @d
    jsr lb_ch
    iny
    bne @l
@d:
    rts

; append A in decimal
lb_num:
    sta tmp6
    lda #0
    sta tmp5
    ldy #100
    jsr @digit
    ldy #10
    jsr @digit
    lda tmp6
    ora #'0'
    jmp lb_ch
@digit:
    sty tmp4
    ldx #0
    lda tmp6
@s:
    cmp tmp4
    bcc @e
    sbc tmp4
    inx
    bne @s
@e:
    sta tmp6
    txa
    ora tmp5
    beq @skip
    sta tmp5
    txa
    ora #'0'
    jmp lb_ch
@skip:
    rts

; "a/b" from A and X
lb_frac:
    stx tmp3
    jsr lb_num
    lda #'/'
    jsr lb_ch
    lda tmp3
    jmp lb_num

; Queue LINEBUF columns X..X+Y-1 to row A
lb_put:
    sty tmp3
    stx tmp2
    jsr set_vaddr
    lda tmp3
    jsr vb_open
    ldy tmp2
@l:
    lda LINEBUF,y
    sta VBUF,x
    inx
    iny
    dec tmp3
    bne @l
    jmp vb_close

; ============================================================================
; maths
; ============================================================================

; 16-bit Galois LFSR; returns a byte in A. Clobbers Y.
rand:
    ldy #8
    lda rng
@l:
    asl a
    rol rng+1
    bcc @n
    eor #$39
@n:
    dey
    bne @l
    sta rng
    rts

; A = random number 0..A-1
rand_mod:
    sta mulb
    jsr rand
; A * mulb, high byte in A, low in mula. Clobbers X.
mul_hi:
    sta mula
    lda #0
    ldx #8
    lsr mula
@l:
    bcc @n
    clc
    adc mulb
@n:
    ror a
    ror mula
    dex
    bne @l
    rts

; A = A * 3/4 (weak)
x075:
    lsr a
    sta tmp5
    lsr a
    clc
    adc tmp5
    rts

; A = A * 3/2 (vulnerable), capped
x150:
    sta tmp5
    lsr a
    clc
    adc tmp5
    bcc @ok
    lda #255
@ok:
    rts

; ============================================================================
; main flow
; ============================================================================
main:
    jsr title_screen
    jsr new_run
@loop:
    jsr map_screen
    lda node_type
    cmp #N_REST
    beq @rest
    cmp #N_SHOP
    beq @shop
    cmp #N_CHEST
    beq @chest
    jsr combat
    bcs @dead
    lda node_type
    cmp #N_BOSS
    beq @won
    jsr rewards
    jmp @loop
@rest:
    jsr rest_site
    jmp @loop
@shop:
    jsr shop
    jmp @loop
@chest:
    jsr treasure
    jmp @loop
@dead:
    jsr game_over
    jmp main
@won:
    jsr victory
    jmp main

new_run:
    lda #START_HP
    sta p_hp
    sta p_maxhp
    lda #50
    sta gold
    lda #0
    sta floor
    sta lane
    sta relics
    sta deck_n
    ldx #5
@s:
    lda #0                  ; STRIKE
    jsr add_card
    dex
    bne @s
    ldx #4
@d:
    lda #1                  ; DEFEND
    jsr add_card
    dex
    bne @d
    lda #2                  ; BASH
    jsr add_card
    jmp gen_map

; A = card id. Keeps X.
add_card:
    ldy deck_n
    cpy #DECK_MAX
    bcs @full
    sta deck,y
    inc deck_n
@full:
    rts

; remove deck[X]
remove_card:
@l:
    inx
    cpx deck_n
    bcs @d
    lda deck,x
    sta deck-1,x
    jmp @l
@d:
    dec deck_n
    rts

; A = gold to add (capped at 255)
add_gold:
    clc
    adc gold
    bcc @ok
    lda #255
@ok:
    sta gold
    rts

; heal A hp, up to max
heal:
    clc
    adc p_hp
    bcs @max
    cmp p_maxhp
    bcc @ok
@max:
    lda p_maxhp
@ok:
    sta p_hp
    rts

; ============================================================================
; title
; ============================================================================
title_screen:
    jsr screen_off
    jsr clear_screen
    lda #<pal_title
    sta ptr0
    lda #>pal_title
    sta ptr0+1
    jsr load_palette
    jsr vb_flush
    ; big letters to tiles $70+
    lda #>(PIC_FIRST*16)
    sta PPUADDR
    lda #<(PIC_FIRST*16)
    sta PPUADDR
    lda #<title_chr
    sta ptr0
    lda #>title_chr
    sta ptr0+1
    ldx #TITLE_NTILES
    jsr upload_tiles
    ; "TOWER"
    lda #<title_w1_top
    sta ptr0
    lda #>title_w1_top
    sta ptr0+1
    lda #5
    ldx #11
    ldy #TITLE_W1_LEN
    jsr put_tiles
    lda #<title_w1_bot
    sta ptr0
    lda #>title_w1_bot
    sta ptr0+1
    lda #6
    ldx #11
    ldy #TITLE_W1_LEN
    jsr put_tiles
    lda #<title_w2_top
    sta ptr0
    lda #>title_w2_top
    sta ptr0+1
    lda #8
    ldx #8
    ldy #TITLE_W2_LEN
    jsr put_tiles
    lda #<title_w2_bot
    sta ptr0
    lda #>title_w2_bot
    sta ptr0+1
    lda #9
    ldx #8
    ldy #TITLE_W2_LEN
    jsr put_tiles
    ; the tower
    lda #12
    sta loop_i
@tower:
    jsr lb_clear
    lda loop_i
    cmp #12
    bne @body
    ldx #12                 ; battlements
@bat:
    lda #T_BRICK
    sta LINEBUF,x
    inx
    inx
    cpx #20
    bcc @bat
    jmp @put
@body:
    ldx #12
    lda #T_BRICK
@row:
    sta LINEBUF,x
    inx
    cpx #20
    bcc @row
    lda loop_i
    cmp #15
    beq @window
    cmp #16
    beq @window
    cmp #21
    bcc @put
    lda #0                  ; door
    sta LINEBUF+15
    sta LINEBUF+16
    jmp @put
@window:
    lda #0
    sta LINEBUF+15
    sta LINEBUF+16
@put:
    lda loop_i
    ldx #12
    ldy #8
    jsr lb_put
    inc loop_i
    lda loop_i
    cmp #24
    bcc @tower
    jsr attr_box
    .byte 8, 4, 24, 12, 3
    jsr attr_box
    .byte 12, 12, 20, 24, 1
    jsr attr_flush
    jsr print
    .byte 25, 6, "A DECKBUILDING CLIMB", 0
    jsr print
    .byte 27, 10, "PRESS START", 0
    jsr screen_on
@wait:
    jsr next_frame
    lda pad_new
    and #BTN_START|BTN_A
    beq @wait
    lda nmi_count            ; mix the wait time into the seed
    eor rng+1
    ora #1
    sta rng+1
    rts

; Queue Y tiles from ptr0 to row A, column X.
put_tiles:
    sty tmp3
    jsr set_vaddr
    lda tmp3
    jsr vb_open
    ldy #0
@l:
    lda (ptr0),y
    sta VBUF,x
    inx
    iny
    cpy tmp3
    bne @l
    jmp vb_close

; ============================================================================
; map
; ============================================================================
gen_map:
    ldx #0                  ; floor
@f:
    stx loop_i
    ldy #0
@l:
    sty loop_j
    lda loop_i
    beq @fight
    cmp #5
    beq @chest
    cmp #FLOORS-1
    beq @rest
    lda #20
    jsr rand_mod
    cmp #10
    bcc @fight
    cmp #13
    bcc @elite
    cmp #16
    bcc @restr
    cmp #19
    bcc @shop
    bcs @chest
@elite:
    lda loop_i
    cmp #3
    bcc @fight
    lda #N_ELITE
    bne @put
@restr:
    lda loop_i
    cmp #3
    bcc @fight
    cmp #FLOORS-2
    bcs @fight
@rest:
    lda #N_REST
    bne @put
@shop:
    lda #N_SHOP
    bne @put
@chest:
    lda #N_CHEST
    bne @put
@fight:
    lda #N_FIGHT
@put:
    pha
    lda loop_i
    asl a
    asl a
    ora loop_j
    tax
    pla
    sta map,x
    ldy loop_j
    iny
    cpy #4
    bcc @l
    ldx loop_i
    inx
    cpx #FLOORS
    bcc @f
    rts

node_tile:
    .byte 0, T_FIGHT, T_ELITE, T_REST, T_SHOP, T_CHEST, T_BOSS
node_pal:
    .byte 0, 0, 1, 2, 3, 3, 1

; row of floor A (0 = bottom) -> A
floor_row:
    asl a
    sta tmp0
    lda #26
    sec
    sbc tmp0
    rts

map_screen:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    ; nodes
    lda #0
    sta loop_i
@f:
    lda #0
    sta loop_j
@n:
    lda loop_i
    asl a
    asl a
    ora loop_j
    tax
    lda map,x
    sta tmp3
    and #$7F
    tay
    lda node_tile,y
    ldx tmp3
    bpl @nv
    lda #T_VISITED
@nv:
    sta tmp3
    lda loop_j              ; column 3 + 4*lane
    asl a
    asl a
    adc #3
    sta tmp2
    lda loop_i
    jsr floor_row
    sta tmp1
    ldx tmp2
    jsr set_vaddr
    lda #1
    jsr vb_open
    lda tmp3
    sta VBUF,x
    inx
    jsr vb_close
    ; colour
    lda loop_i
    asl a
    asl a
    ora loop_j
    tax
    lda map,x
    bmi @gray
    and #$7F
    tax
    lda node_pal,x
    jmp @pal
@gray:
    lda #0
@pal:
    ldx tmp2
    ldy tmp1
    jsr attr_set
    inc loop_j
    lda loop_j
    cmp #4
    bcc @n
    inc loop_i
    lda loop_i
    cmp #FLOORS
    bcc @f
    ; boss
    lda #2
    ldx #9
    jsr set_vaddr
    lda #1
    jsr vb_open
    lda #T_BOSS
    sta VBUF,x
    inx
    jsr vb_close
    lda #1
    ldx #8
    ldy #2
    jsr attr_set
    jsr print
    .byte 2, 11, "BOSS", 0
    jsr print
    .byte 28, 3, "START", 0
    ; side panel
    jsr draw_run_stats
    jsr print
    .byte 10, 20, "ROOMS", 0
    jsr legend
    jsr print
    .byte 24, 20, "A: GO", 0
    jsr print
    .byte 25, 20, "SELECT: DECK", 0
    jsr attr_flush
    jsr screen_on
    ; choose the next room
    lda floor
    cmp #FLOORS
    bcc @pick
    lda #1                  ; boss
    sta cursor
    lda #N_BOSS
    sta node_type
@bwait:
    lda #2*8-1
    sta OAM
    lda #8*8
    sta OAM+3
    lda #T_CURSOR
    sta OAM+1
    lda #0
    sta OAM+2
    jsr next_frame
    lda pad_new
    and #BTN_SEL
    beq @bnosel
    jsr view_deck
    jmp map_screen
@bnosel:
    lda pad_new
    and #BTN_A
    beq @bwait
    inc floor
    rts
@pick:
    lda floor
    bne @lim
    lda #0
    sta tmp6                ; lowest lane
    lda #3
    sta tmp7
    lda #0
    sta cursor
    beq @loop
@lim:
    ldx lane
    dex
    bpl @lo
    ldx #0
@lo:
    stx tmp6
    ldx lane
    inx
    cpx #4
    bcc @hi
    ldx #3
@hi:
    stx tmp7
    lda lane
    sta cursor
@loop:
    lda tmp6
    sta loop_i
    lda tmp7
    sta loop_j
    lda floor
    jsr floor_row
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta OAM
    lda cursor
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc #16
    sta OAM+3
    lda #T_CURSOR
    sta OAM+1
    lda #0
    sta OAM+2
    jsr next_frame
    lda loop_i
    sta tmp6
    lda loop_j
    sta tmp7
    lda pad_new
    and #BTN_LEFT
    beq @nl
    lda cursor
    cmp tmp6
    beq @nl
    dec cursor
@nl:
    lda pad_new
    and #BTN_RIGHT
    beq @nr
    lda cursor
    cmp tmp7
    beq @nr
    inc cursor
@nr:
    lda pad_new
    and #BTN_SEL
    beq @nsel
    jsr view_deck
    jmp map_screen
@nsel:
    lda pad_new
    and #BTN_A
    beq @loop
    lda cursor
    sta lane
    lda floor
    asl a
    asl a
    ora lane
    tax
    lda map,x
    sta node_type
    ora #$80
    sta map,x
    inc floor
    rts

legend:
    ldx #0
@l:
    stx loop_i
    txa
    asl a
    adc #12
    sta tmp1                ; row
    ldx #20
    jsr set_vaddr
    lda #1
    jsr vb_open
    ldy loop_i
    lda legend_tile,y
    sta VBUF,x
    inx
    jsr vb_close
    ldy loop_i
    lda legend_txt_lo,y
    sta ptr0
    lda legend_txt_hi,y
    sta ptr0+1
    lda tmp1
    sta tmp0
    lda #22
    sta tmp1
    jsr text_at
    ldy loop_i
    lda legend_pal,y
    sta ar_pal
    lda tmp0
    sta ar_y
    ldx #20
@c:
    stx ar_x
    lda ar_pal
    ldy ar_y
    jsr attr_set
    ldx ar_x
    inx
    inx
    cpx #32
    bcc @c
    ldx loop_i
    inx
    cpx #5
    bcc @l
    rts

legend_tile: .byte T_FIGHT, T_ELITE, T_REST, T_SHOP, T_CHEST
legend_pal:  .byte 0, 1, 2, 3, 3
legend_txt_lo: .lo lg0, lg1, lg2, lg3, lg4
legend_txt_hi: .hi lg0, lg1, lg2, lg3, lg4
lg0: .byte "FIGHT", 0
lg1: .byte "ELITE", 0
lg2: .byte "REST", 0
lg3: .byte "SHOP", 0
lg4: .byte "TREASURE", 0

; HP / gold / floor / relics on rows 3-7, column 20
draw_run_stats:
    jsr lb_clear
    lda #T_HEART
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda p_hp
    ldx p_maxhp
    jsr lb_frac
    lda #3
    ldx #0
    ldy #12
    jsr lb_put_at20
    jsr lb_clear
    ldx #<s_gold
    ldy #>s_gold
    jsr lb_strxy
    lda gold
    jsr lb_num
    lda #4
    jsr lb_put_at20
    jsr lb_clear
    ldx #<s_floor
    ldy #>s_floor
    jsr lb_strxy
    lda floor
    jsr lb_num
    lda #5
    jsr lb_put_at20
    jsr lb_clear
    ldx #<s_relics
    ldy #>s_relics
    jsr lb_strxy
    jsr count_relics
    jsr lb_num
    lda #6
    jsr lb_put_at20
    jsr lb_clear
    ldx #<s_deck
    ldy #>s_deck
    jsr lb_strxy
    lda deck_n
    jsr lb_num
    lda #7
; row A: LINEBUF 0..11 to columns 20..31
lb_put_at20:
    pha
    ldx #11
@m:
    lda LINEBUF,x
    sta LINEBUF+20,x
    dex
    bpl @m
    pla
    ldx #20
    ldy #12
    jmp lb_put

s_gold:   .byte "GOLD ", 0
s_floor:  .byte "FLOOR ", 0
s_relics: .byte "RELICS ", 0
s_deck:   .byte "DECK ", 0

count_relics:
    lda relics
    ldx #0
@l:
    lsr a
    bcc @n
    inx
@n:
    cmp #0
    bne @l
    txa
    rts

; ============================================================================
; deck list (view / upgrade / remove)
; ============================================================================
view_deck:
    lda #0
; A = mode: 0 view, 1 upgrade, 2 remove. Returns A = deck index or $FF.
deck_pick:
    sta deck_mode
    lda #0
    sta cursor
    lda #$FF
    sta page
@redraw:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    lda deck_mode
    bne @m1
    jsr print
    .byte 1, 2, "YOUR DECK", 0
    jmp @mdone
@m1:
    cmp #1
    bne @m2
    jsr print
    .byte 1, 2, "UPGRADE WHICH CARD?", 0
    jmp @mdone
@m2:
    jsr print
    .byte 1, 2, "REMOVE WHICH CARD?", 0
@mdone:
    jsr print
    .byte 28, 2, "B: BACK", 0
    lda cursor
    jsr deck_page_of
    sta page
    jsr draw_deck_page
    jsr screen_on
@loop:
    jsr deck_cursor
    jsr next_frame
    lda pad_new
    and #BTN_UP
    beq @nu
    lda cursor
    beq @nu
    dec cursor
    jsr deck_moved
@nu:
    lda pad_new
    and #BTN_DOWN
    beq @nd
    ldx cursor
    inx
    cpx deck_n
    bcs @nd
    stx cursor
    jsr deck_moved
@nd:
    lda pad_new
    and #BTN_B
    beq @nb
    lda #$FF
    rts
@nb:
    lda pad_new
    and #BTN_A
    beq @loop
    lda deck_mode
    beq @loop
    cmp #1
    bne @take
    ldx cursor
    lda deck,x
    cmp #UPG
    bcs @loop               ; already upgraded
@take:
    lda deck_mode
    cmp #2
    bne @ok
    lda deck_n
    cmp #6
    bcc @loop               ; keep at least 5 cards
@ok:
    lda cursor
    rts

deck_page_of:
    cmp #20
    lda #0
    bcc @p
    lda #1
@p:
    rts

deck_moved:
    lda cursor
    jsr deck_page_of
    cmp page
    beq @same
    sta page
    jsr draw_deck_page
    rts
@same:
    jmp draw_deck_desc

deck_cursor:
    lda cursor
    jsr deck_page_of
    beq @p0
    lda cursor
    sec
    sbc #20
    jmp @p
@p0:
    lda cursor
@p:
    clc
    adc #3
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta OAM
    lda #8
    sta OAM+3
    lda #T_CURSOR
    sta OAM+1
    lda #0
    sta OAM+2
    rts

; rows 3..22: cards page*20 .. page*20+19
draw_deck_page:
    lda #0
    sta loop_i
@l:
    jsr lb_clear
    lda page
    beq @p0
    lda #20
@p0:
    clc
    adc loop_i
    cmp deck_n
    bcs @put
    tax
    lda deck,x
    tax
    lda card_cost,x
    ora #'0'
    sta LINEBUF+2
    lda card_name_lo,x
    sta ptr0
    lda card_name_hi,x
    sta ptr0+1
    lda #4
    sta lb_pos
    jsr lb_str
@put:
    lda loop_i
    clc
    adc #3
    ldx #2
    ldy #15
    jsr lb_put
    inc loop_i
    lda loop_i
    cmp #20
    bcc @l
    lda deck_n
    cmp #21
    bcc @np
    jsr print
    .byte 23, 4, "MORE...", 0
@np:
draw_deck_desc:
    jsr lb_clear
    ldx cursor
    lda deck,x
    tax
    lda card_desc_lo,x
    sta ptr0
    lda card_desc_hi,x
    sta ptr0+1
    lda #2
    sta lb_pos
    jsr lb_str
    lda #25
    ldx #2
    ldy #28
    jmp lb_put

; ============================================================================
; generic menu: ptr1 -> rows of the menu_n options; sprite cursor at column 1
; returns A = choice, or $FF on B when menu_cancel is set
; ============================================================================
menu:
@loop:
    ldy cursor
    lda (ptr1),y
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta OAM
    lda #8
    sta OAM+3
    lda #T_CURSOR
    sta OAM+1
    lda #0
    sta OAM+2
    jsr next_frame
    jsr update_fx
    lda pad_new
    and #BTN_UP
    beq @nu
    lda cursor
    beq @nu
    dec cursor
@nu:
    lda pad_new
    and #BTN_DOWN
    beq @nd
    ldx cursor
    inx
    cpx menu_n
    bcs @nd
    stx cursor
@nd:
    lda pad_new
    and #BTN_B
    beq @nb
    lda menu_cancel
    beq @nb
    lda #$FF
    rts
@nb:
    lda pad_new
    and #BTN_A
    beq @loop
    lda cursor
    rts

; Card on rows A and A+1: cost and name, then the description. X = card or $FF.
draw_card_row:
    sta dc_row
    stx dc_card
    jsr lb_clear
    ldx dc_card
    cpx #$FF
    beq @b1
    lda card_cost,x
    ora #'0'
    sta LINEBUF+2
    lda card_name_lo,x
    sta ptr0
    lda card_name_hi,x
    sta ptr0+1
    lda #4
    sta lb_pos
    jsr lb_str
@b1:
    lda dc_row
    ldx #2
    ldy #15
    jsr lb_put
    jsr lb_clear
    ldx dc_card
    cpx #$FF
    beq @b2
    lda card_desc_lo,x
    sta ptr0
    lda card_desc_hi,x
    sta ptr0+1
    lda #4
    sta lb_pos
    jsr lb_str
@b2:
    lda dc_row
    clc
    adc #1
    ldx #4
    ldy #26
    jmp lb_put

type_pal: .byte 1, 2, 0     ; attack red, skill blue, power white

; attribute rows for a card at rows A, A+1 (A even), palette from card X
card_attr:
    sta ar_y
    lda card_type,x
    tax
    lda type_pal,x
    sta ar_pal
    ldx #0
@l:
    stx ar_x
    lda ar_pal
    ldy ar_y
    jsr attr_set
    ldx ar_x
    inx
    inx
    cpx #32
    bcc @l
    rts

; 3 different reward cards into choice[]; A = 1 for better odds (elites)
gen_choices:
    sta tmp7
    lda #$FF
    sta choice
    sta choice+1
    sta choice+2
    ldx #0
@next:
    stx loop_i
@retry:
    lda #100
    jsr rand_mod
    ldx tmp7
    beq @norm
    cmp #25
    bcc @rare
    cmp #60
    bcc @unc
    bcs @com
@norm:
    cmp #8
    bcc @rare
    cmp #40
    bcc @unc
@com:
    lda #CARDS_COMMON_N
    jsr rand_mod
    tax
    lda cards_common,x
    jmp @got
@unc:
    lda #CARDS_UNCOMMON_N
    jsr rand_mod
    tax
    lda cards_uncommon,x
    jmp @got
@rare:
    lda #CARDS_RARE_N
    jsr rand_mod
    tax
    lda cards_rare,x
@got:
    cmp choice
    beq @retry
    cmp choice+1
    beq @retry
    ldx loop_i
    sta choice,x
    inx
    cpx #3
    bcc @next
    rts

; X = random relic not owned yet, or $FF
random_relic:
    lda relics
    cmp #$FF
    bne @some
    ldx #$FF
    rts
@some:
    lda #NUM_RELICS
    jsr rand_mod
    tax
    lda relics
    and bit_mask,x
    bne @some
    rts

bit_mask: .byte $01, $02, $04, $08, $10, $20, $40, $80

; own relic X
grant_relic:
    lda relics
    ora bit_mask,x
    sta relics
    cpx #4                  ; HEART STONE: +12 max hp
    bne @n
    lda p_maxhp
    clc
    adc #12
    sta p_maxhp
    lda #12
    jsr heal
@n:
    rts

; relic X name on row A at column 4, description below
show_relic:
    sta tmp0
    stx loop_j
    lda #4
    sta tmp1
    lda relic_name_lo,x
    sta ptr0
    lda relic_name_hi,x
    sta ptr0+1
    jsr text_at
    lda #3
    sta tmp1
    ldx tmp0
    lda #T_GEM
    jsr put_tile_at
    inc tmp0
    lda #4
    sta tmp1
    ldx loop_j
    lda relic_desc_lo,x
    sta ptr0
    lda relic_desc_hi,x
    sta ptr0+1
    jmp text_at

; tile A at row X, column tmp1
put_tile_at:
    pha
    txa
    ldx tmp1
    jsr set_vaddr
    lda #1
    jsr vb_open
    pla
    sta VBUF,x
    inx
    jmp vb_close

; ============================================================================
; rewards after a fight
; ============================================================================
rewards:
    lda #11                 ; gold: 10-20, elites +15, LUCKY COIN +10
    jsr rand_mod
    clc
    adc #10
    ldx node_type
    cpx #N_ELITE
    bne @ng
    adc #15
@ng:
    sta gold_gain
    lda relics
    and #R_COIN
    beq @nc
    lda gold_gain
    clc
    adc #10
    sta gold_gain
@nc:
    lda gold_gain
    jsr add_gold
    lda #$FF
    sta reward_relic
    lda node_type
    cmp #N_ELITE
    bne @nr
    jsr random_relic
    stx reward_relic
    cpx #$FF
    beq @nr
    jsr grant_relic
@nr:
    ldx node_type
    lda #0
    cpx #N_ELITE
    bne @gc
    lda #1
@gc:
    jsr gen_choices
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    jsr print
    .byte 2, 12, "VICTORY!", 0
    jsr lb_clear
    lda #'+'
    jsr lb_ch
    lda gold_gain
    jsr lb_num
    ldx #<s_gold2
    ldy #>s_gold2
    jsr lb_strxy
    lda #4
    ldx #0
    ldy #20
    jsr lb_put_shift4
    ldx reward_relic
    cpx #$FF
    beq @norel
    lda #5
    jsr show_relic
@norel:
    jsr print
    .byte 8, 2, "TAKE A CARD:", 0
    lda #0
    sta loop_i
@cards:
    ldx loop_i
    lda reward_rows,x
    pha
    lda choice,x
    tax
    pla
    jsr draw_card_row
    ldx loop_i
    lda reward_rows,x
    pha
    lda choice,x
    tax
    pla
    jsr card_attr
    inc loop_i
    lda loop_i
    cmp #3
    bcc @cards
    jsr print
    .byte 22, 4, "SKIP", 0
    jsr attr_flush
    jsr screen_on
    lda #<reward_rows
    sta ptr1
    lda #>reward_rows
    sta ptr1+1
    lda #4
    sta menu_n
    lda #0
    sta menu_cancel
    sta cursor
    jsr menu
    cmp #3
    bcs @skip
    tax
    lda choice,x
    jsr add_card
@skip:
    rts

reward_rows: .byte 10, 14, 18, 22
s_gold2: .byte " GOLD", 0

; LINEBUF 0..19 -> row A columns 4..23
lb_put_shift4:
    pha
    ldx #19
@m:
    lda LINEBUF,x
    sta LINEBUF+4,x
    dex
    bpl @m
    pla
    ldx #4
    ldy #20
    jmp lb_put

; ============================================================================
; rest site
; ============================================================================
rest_site:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    jsr print
    .byte 3, 11, "REST SITE", 0
    lda #T_REST
    ldx #6
    stx tmp1
    ldx #3
    jsr put_tile_at
    jsr lb_clear
    ldx #<s_restheal
    ldy #>s_restheal
    jsr lb_strxy
    jsr rest_amount
    jsr lb_num
    ldx #<s_hp
    ldy #>s_hp
    jsr lb_strxy
    lda #10
    ldx #0
    ldy #20
    jsr lb_put_shift4
    jsr print
    .byte 14, 4, "UPGRADE A CARD", 0
    jsr lb_clear
    lda #T_HEART
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda p_hp
    ldx p_maxhp
    jsr lb_frac
    lda #6
    ldx #0
    ldy #20
    jsr lb_put_shift4
    jsr attr_box
    .byte 0, 10, 32, 12, 2
    jsr attr_flush
    jsr screen_on
    lda #<rest_rows
    sta ptr1
    lda #>rest_rows
    sta ptr1+1
    lda #2
    sta menu_n
    lda #0
    sta menu_cancel
    sta cursor
    jsr menu
    cmp #0
    bne @up
    jsr rest_amount
    jmp heal
@up:
    lda #1
    jsr deck_pick
    cmp #$FF
    bne @do
    jmp rest_site
@do:
    tax
    lda deck,x
    clc
    adc #UPG
    sta deck,x
    rts

rest_rows: .byte 10, 14
s_restheal: .byte "REST: HEAL ", 0
s_hp: .byte " HP", 0

; 30% of max hp
rest_amount:
    lda p_maxhp
    lsr a
    lsr a
    sta tmp0
    lsr a
    lsr a
    clc
    adc tmp0
    rts

; ============================================================================
; treasure
; ============================================================================
treasure:
    jsr random_relic
    stx reward_relic
    cpx #$FF
    beq @gold
    jsr grant_relic
    jmp @show
@gold:
    lda #50
    jsr add_gold
@show:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    lda #T_CHEST
    ldx #4
    stx tmp1
    ldx #4
    jsr put_tile_at
    jsr print
    .byte 4, 6, "TREASURE!", 0
    ldx reward_relic
    cpx #$FF
    beq @g
    jsr print
    .byte 8, 4, "YOU FIND A RELIC:", 0
    lda #11
    ldx reward_relic
    jsr show_relic
    jmp @wait
@g:
    jsr print
    .byte 8, 4, "YOU FIND 50 GOLD", 0
@wait:
    jsr attr_box
    .byte 0, 4, 32, 6, 3
    jsr attr_flush
    jsr print
    .byte 20, 4, "A: CONTINUE", 0
    jsr screen_on
    jmp wait_a

wait_a:
    jsr next_frame
    lda pad_new
    and #BTN_A|BTN_START
    beq wait_a
    rts

; ============================================================================
; shop
; ============================================================================
SHOP_REMOVE = 60
shop:
    lda #0
    jsr gen_choices
    ldx #2
@p:
    lda #0
    sta sold,x
    ldy choice,x
    lda card_rar,y
    tay
    lda rarity_price,y
    sta price,x
    dex
    bpl @p
    lda #0
    sta removed
    sta cursor
@redraw:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    jsr print
    .byte 2, 4, "SHOP", 0
    jsr lb_clear
    ldx #<s_gold
    ldy #>s_gold
    jsr lb_strxy
    lda gold
    jsr lb_num
    lda #2
    ldx #0
    ldy #12
    jsr lb_put_at20
    lda #0
    sta loop_i
@cards:
    ldx loop_i
    lda sold,x
    beq @forsale
    lda shop_rows,x
    tay
    lda #$FF
    tax
    tya
    jsr draw_card_row
    ldx loop_i
    lda shop_rows,x
    sta tmp0
    lda #4
    sta tmp1
    lda #<s_sold
    sta ptr0
    lda #>s_sold
    sta ptr0+1
    jsr text_at
    jmp @nextc
@forsale:
    lda shop_rows,x
    pha
    lda choice,x
    tax
    pla
    jsr draw_card_row
    ldx loop_i
    lda shop_rows,x
    pha
    lda choice,x
    tax
    pla
    jsr card_attr
    jsr lb_clear
    ldx loop_i
    lda price,x
    jsr lb_num
    lda #'G'
    jsr lb_ch
    ldx loop_i
    lda shop_rows,x
    jsr lb_put_at20
@nextc:
    inc loop_i
    lda loop_i
    cmp #3
    bcc @cards
    lda removed
    bne @gone
    jsr print
    .byte 18, 4, "REMOVE A CARD", 0
    jsr print
    .byte 18, 20, "60G", 0
    jmp @leave
@gone:
    jsr print
    .byte 18, 4, "(CARD REMOVED)", 0
@leave:
    jsr print
    .byte 22, 4, "LEAVE", 0
    jsr attr_flush
    jsr screen_on
@menu:
    lda #<shop_rows
    sta ptr1
    lda #>shop_rows
    sta ptr1+1
    lda #5
    sta menu_n
    lda #0
    sta menu_cancel
    jsr menu
    cmp #4
    bne @nleave
    rts
@nleave:
    cmp #3
    beq @remove
    tax
    lda sold,x
    bne @menu
    lda gold
    cmp price,x
    bcc @poor
    sbc price,x
    sta gold
    lda #1
    sta sold,x
    lda choice,x
    jsr add_card
    jmp @redraw
@remove:
    lda removed
    bne @menu
    lda gold
    cmp #SHOP_REMOVE
    bcc @poor
    lda #2
    jsr deck_pick
    cmp #$FF
    beq @back
    tax
    jsr remove_card
    lda gold
    sec
    sbc #SHOP_REMOVE
    sta gold
    lda #1
    sta removed
@back:
    lda #3
    sta cursor
    jmp @redraw
@poor:
    jsr print
    .byte 26, 4, "NOT ENOUGH GOLD", 0
    jmp @menu

shop_rows: .byte 6, 10, 14, 18, 22
rarity_price: .byte 30, 45, 70, 100
s_sold: .byte "-- SOLD --   ", 0

; ============================================================================
; end screens
; ============================================================================
game_over:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    jsr print
    .byte 10, 9, "YOU HAVE FALLEN", 0
    jsr lb_clear
    ldx #<s_reached
    ldy #>s_reached
    jsr lb_strxy
    lda floor
    jsr lb_num
    lda #13
    ldx #0
    ldy #20
    jsr lb_put_shift4
    jsr print
    .byte 20, 10, "PRESS START", 0
    jsr attr_box
    .byte 0, 10, 32, 12, 1
    jsr attr_flush
    jsr screen_on
    jmp wait_a

s_reached: .byte "     REACHED FLOOR ", 0

victory:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    jsr print
    .byte 8, 5, "THE DRAGON IS SLAIN!", 0
    jsr print
    .byte 11, 5, "THE TOWER IS YOURS.", 0
    jsr lb_clear
    ldx #<s_deckfin
    ldy #>s_deckfin
    jsr lb_strxy
    lda deck_n
    jsr lb_num
    ldx #<s_cards
    ldy #>s_cards
    jsr lb_strxy
    lda #15
    ldx #0
    ldy #20
    jsr lb_put_shift4
    jsr print
    .byte 20, 10, "PRESS START", 0
    jsr attr_box
    .byte 0, 8, 32, 12, 3
    jsr attr_flush
    jsr screen_on
    jmp wait_a

s_deckfin: .byte "FINAL DECK: ", 0
s_cards: .byte " CARDS", 0

; ============================================================================
; combat
; ============================================================================
; returns C=1 if the player died
combat:
    ; pick the enemy
    lda node_type
    cmp #N_BOSS
    bne @nb
    lda #BOSS_ID
    jmp @got
@nb:
    cmp #N_ELITE
    bne @nf
    lda #POOL_ELITE_N
    jsr rand_mod
    tax
    lda pool_elite,x
    jmp @got
@nf:
    lda floor
    cmp #4
    bcs @hard
    lda #POOL_EASY_N
    jsr rand_mod
    tax
    lda pool_easy,x
    jmp @got
@hard:
    lda #POOL_HARD_N
    jsr rand_mod
    tax
    lda pool_hard,x
@got:
    sta e_id
    tax
    lda en_hpmax,x
    sec
    sbc en_hpmin,x
    clc
    adc #1
    jsr rand_mod
    ldx e_id
    clc
    adc en_hpmin,x
    sta e_hp
    sta e_maxhp
    lda #0
    sta e_block
    sta e_str
    sta e_weak
    sta e_vuln
    sta e_movei
    sta p_block
    sta p_str
    sta p_weak
    sta p_vuln
    sta p_metal
    sta p_fury
    sta p_fort
    sta turn
    sta e_flash
    sta p_flash
    sta msg_timer
    sta hand_n
    sta disc_n
    lda relics
    and #R_HORN
    beq @nh
    lda #2
    sta e_vuln
@nh:
    lda relics
    and #R_RING
    beq @nr
    lda #1
    sta p_str
@nr:
    ; draw pile = shuffled deck
    ldx #0
@cp:
    lda deck,x
    sta drawp,x
    inx
    cpx deck_n
    bcc @cp
    stx draw_n
    jsr shuffle_draw
    jsr combat_screen
@turn:
    jsr start_turn
    jsr player_turn
    bcs @won
    jsr end_turn
    jsr enemy_turn
    lda p_hp
    beq @lost
    jmp @turn
@won:
    lda #$FF
    sta OAM
    lda #0
    sta e_flash
    jsr enemy_gone
    jsr print
    .byte 5, 10, "VICTORY!", 0
    jsr print
    .byte 6, 10, "        ", 0
    lda relics
    and #R_VIAL
    beq @nv
    lda #5
    jsr heal
@nv:
    lda #70
    jsr delay
    clc
    rts
@lost:
    lda #90
    jsr delay
    sec
    rts

; Fisher-Yates on the draw pile
shuffle_draw:
    ldx draw_n
    dex
    beq @d
    bmi @d
@l:
    stx loop_i
    inx
    txa
    jsr rand_mod            ; 0..i
    tay
    ldx loop_i
    lda drawp,x
    pha
    lda drawp,y
    sta drawp,x
    pla
    sta drawp,y
    dex
    bne @l
@d:
    rts

combat_screen:
    jsr screen_off
    jsr clear_screen
    jsr load_main_palette
    jsr set_enemy_pal
    jsr vb_flush
    ; enemy tiles to $70+
    lda #>(PIC_FIRST*16)
    sta PPUADDR
    lda #<(PIC_FIRST*16)
    sta PPUADDR
    ldx e_id
    lda en_chr_lo,x
    sta ptr0
    lda en_chr_hi,x
    sta ptr0+1
    lda en_ntiles,x
    tax
    jsr upload_tiles
    ; picture, 8x8 tiles at rows 2-9, columns 20-27
    ldx e_id
    lda en_map_lo,x
    sta ptr0
    lda en_map_hi,x
    sta ptr0+1
    lda #0
    sta loop_i
@r:
    lda loop_i
    clc
    adc #2
    ldx #20
    ldy #8
    jsr put_tiles
    lda ptr0
    clc
    adc #8
    sta ptr0
    bcc @nc
    inc ptr0+1
@nc:
    inc loop_i
    lda loop_i
    cmp #8
    bcc @r
    jsr attr_box
    .byte 20, 2, 28, 10, 3
    jsr attr_flush
    ; the player, 16 sprites at (32,32)
    ldx #0
    ldy #4
@s:
    txa
    and #$0C
    asl a
    clc
    adc #31
    sta OAM,y
    lda player_tiles,x
    sta OAM+1,y
    lda #1
    sta OAM+2,y
    txa
    and #3
    asl a
    asl a
    asl a
    adc #32
    sta OAM+3,y
    iny
    iny
    iny
    iny
    inx
    cpx #16
    bcc @s
    jsr draw_header
    jsr print
    .byte 28, 22, "B:END", 0
    jsr screen_on
    rts

; enemy colours into BG palette 3
set_enemy_pal:
    lda #$3F
    sta vaddr+1
    lda #$0D
    sta vaddr
    lda #3
    jsr vb_open
    lda e_id
    sta tmp0
    asl a
    adc tmp0
    tay
    lda en_pal,y
    sta VBUF,x
    lda en_pal+1,y
    sta VBUF+1,x
    lda en_pal+2,y
    sta VBUF+2,x
    inx
    inx
    inx
    jmp vb_close

; A = colour for all of BG palette 3
fill_enemy_pal:
    pha
    lda #$3F
    sta vaddr+1
    lda #$0D
    sta vaddr
    lda #3
    jsr vb_open
    pla
    sta VBUF,x
    sta VBUF+1,x
    sta VBUF+2,x
    inx
    inx
    inx
    jmp vb_close

enemy_gone:
    lda #$0F
    jmp fill_enemy_pal

; A = colour for the player's sprite palette
fill_player_pal:
    pha
    lda #$3F
    sta vaddr+1
    lda #$15
    sta vaddr
    lda #3
    jsr vb_open
    pla
    sta VBUF,x
    sta VBUF+1,x
    sta VBUF+2,x
    inx
    inx
    inx
    jmp vb_close

restore_player_pal:
    lda #$3F
    sta vaddr+1
    lda #$15
    sta vaddr
    lda #3
    jsr vb_open
    lda pal_main+$15
    sta VBUF,x
    lda pal_main+$16
    sta VBUF+1,x
    lda pal_main+$17
    sta VBUF+2,x
    inx
    inx
    inx
    jmp vb_close

; flash timers and the message line; call once a frame in combat
update_fx:
    lda e_flash
    beq @np
    dec e_flash
    bne @np
    jsr set_enemy_pal
@np:
    lda p_flash
    beq @nm
    dec p_flash
    bne @nm
    jsr restore_player_pal
@nm:
    lda msg_timer
    beq @d
    dec msg_timer
    bne @d
    jsr lb_clear
    lda #29
    ldx #0
    ldy #32
    jsr lb_put
@d:
    rts

; A frames, with effects
delay:
    sta loop_j
@l:
    jsr wait_frame
    jsr update_fx
    dec loop_j
    bne @l
    rts

draw_header:
    jsr lb_clear
    lda #1
    sta lb_pos
    ldx #<s_floor
    ldy #>s_floor
    jsr lb_strxy
    lda floor
    jsr lb_num
    lda #4
    clc
    adc lb_pos
    sta lb_pos
    ldx #<s_gold
    ldy #>s_gold
    jsr lb_strxy
    lda gold
    jsr lb_num
    lda #24
    sta lb_pos
    lda #T_GEM
    jsr lb_ch
    jsr count_relics
    jsr lb_num
    lda #0
    ldx #1
    ldy #30
    jmp lb_put

; ---- turn structure
start_turn:
    inc turn
    lda p_fort
    bne @keep
    lda #0
    sta p_block
@keep:
    lda #3
    sta energy
    lda #5
    sta tmp0
    lda turn
    cmp #1
    bne @n1
    lda relics
    and #R_LANTERN
    beq @nl
    inc energy
@nl:
    lda relics
    and #R_OAK
    beq @no
    lda #8
    jsr add_block
@no:
    lda relics
    and #R_SATCHEL
    beq @n1
    lda #7
    sta tmp0
@n1:
    lda p_str
    clc
    adc p_fury
    sta p_str
    jsr pick_intent
    lda tmp0
    jsr draw_cards
    jsr draw_intent
    jsr draw_status
    jsr draw_piles
    lda #0
    jmp draw_hand_from

; A = block to add (capped)
add_block:
    clc
    adc p_block
    bcc @ok
    lda #255
@ok:
    sta p_block
    rts

pick_intent:
    ldx e_id
    lda en_pat_lo,x
    sta ptr0
    lda en_pat_hi,x
    sta ptr0+1
    ldy e_movei
    lda (ptr0),y
    cmp #$FF
    bne @ok
    ldy #0
    sty e_movei
    lda (ptr0),y
@ok:
    sta e_move
    rts

; draw A cards
draw_cards:
    sta loop_i
@l:
    lda loop_i
    beq @d
    dec loop_i
    lda hand_n
    cmp #HAND_MAX
    bcs @d
    lda draw_n
    bne @take
    lda disc_n
    beq @d
    ; discard becomes the draw pile
    tax
@mv:
    lda discp-1,x
    sta drawp-1,x
    dex
    bne @mv
    lda disc_n
    sta draw_n
    lda #0
    sta disc_n
    jsr shuffle_draw
@take:
    dec draw_n
    ldx draw_n
    lda drawp,x
    ldx hand_n
    sta hand,x
    inc hand_n
    jmp @l
@d:
    rts

; A = card to the discard pile. Keeps X.
discard:
    ldy disc_n
    cpy #PILE_MAX
    bcs @full
    sta discp,y
    inc disc_n
@full:
    rts

player_turn:
    lda #0
    sta cursor
@loop:
    jsr hand_cursor
    jsr next_frame
    jsr update_fx
    lda pad_new
    and #BTN_UP
    beq @nu
    lda cursor
    beq @nu
    dec cursor
@nu:
    lda pad_new
    and #BTN_DOWN
    beq @nd
    ldx cursor
    inx
    cpx hand_n
    bcs @nd
    stx cursor
@nd:
    lda pad_new
    and #BTN_B
    beq @nb
    lda #$FF
    sta OAM
    clc
    rts
@nb:
    lda pad_new
    and #BTN_A
    beq @loop
    lda hand_n
    beq @loop
    ldx cursor
    jsr play_card
    bcs @cant
    lda e_hp
    bne @alive
    sec
    rts
@alive:
    ldx cursor              ; keep the cursor on a card
    cpx hand_n
    bcc @loop
    ldx hand_n
    dex
    bpl @cx
    ldx #0
@cx:
    stx cursor
    jmp @loop
@cant:
    jsr print
    .byte 29, 7, "NOT ENOUGH ENERGY", 0
    lda #90
    sta msg_timer
    jmp @loop

hand_cursor:
    lda hand_n
    bne @show
    lda #$FF
    sta OAM
    rts
@show:
    lda cursor
    asl a
    adc #HAND_ROW
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta OAM
    lda #8
    sta OAM+3
    lda #T_CURSOR
    sta OAM+1
    lda #0
    sta OAM+2
    rts

; play hand[X]; C=1 if there is not enough energy
play_card:
    stx sel
    lda hand,x
    sta cur_card
    tay
    lda energy
    cmp card_cost,y
    bcs @ok
    sec
    rts
@ok:
    sbc card_cost,y
    sta energy
    ldx sel
@rm:
    inx
    cpx hand_n
    bcs @rmd
    lda hand,x
    sta hand-1,x
    jmp @rm
@rmd:
    dec hand_n
    ; lose hp (never below 1)
    ldy cur_card
    lda card_hpl,y
    beq @nhp
    sta tmp0
    lda p_hp
    sec
    sbc tmp0
    beq @one
    bcs @sethp
@one:
    lda #1
@sethp:
    sta p_hp
    lda #$16
    jsr fill_player_pal
    lda #6
    sta p_flash
@nhp:
    ldy cur_card
    lda card_nrg,y
    clc
    adc energy
    sta energy
    lda card_blk,y
    beq @nblk
    jsr add_block
@nblk:
    ldy cur_card
    lda card_spec,y
    cmp #SP_ENTRENCH
    bne @nent
    lda p_block
    jsr add_block
@nent:
    ; attack
    ldy cur_card
    lda card_hits,y
    sta hits
    lda card_spec,y
    cmp #SP_BODYSLAM
    beq @atk
    lda card_dmg,y
    beq @natk
@atk:
    ldy cur_card
    lda card_spec,y
    cmp #SP_BODYSLAM
    bne @base
    lda p_block
    jmp @calc
@base:
    lda card_dmg,y
@calc:
    jsr p_atk_dmg
    jsr hit_enemy
    jsr draw_status
    lda e_hp
    beq @natk
    dec hits
    beq @natk
    lda #8
    jsr delay
    jmp @atk
@natk:
    ldy cur_card
    lda card_vuln,y
    clc
    adc e_vuln
    sta e_vuln
    lda card_weak,y
    clc
    adc e_weak
    sta e_weak
    lda card_str,y
    clc
    adc p_str
    sta p_str
    lda card_spec,y
    cmp #SP_METAL
    bne @nmet
    lda card_pow,y
    clc
    adc p_metal
    sta p_metal
@nmet:
    lda card_spec,y
    cmp #SP_FURY
    bne @nfury
    lda card_pow,y
    clc
    adc p_fury
    sta p_fury
@nfury:
    lda card_spec,y
    cmp #SP_FORTRESS
    bne @nfort
    lda #1
    sta p_fort
@nfort:
    lda card_draw,y
    beq @ndraw
    jsr draw_cards
@ndraw:
    ; where the card goes
    ldy cur_card
    lda card_type,y
    cmp #2
    beq @gone               ; powers stay in play
    lda card_exh,y
    bne @gone
    lda cur_card
    jsr discard
@gone:
    ldy cur_card
    lda card_spec,y
    cmp #SP_ANGER
    bne @nang
    lda cur_card
    jsr discard
@nang:
    jsr draw_status
    jsr draw_intent
    jsr draw_piles
    lda sel
    jsr draw_hand_from
    clc
    rts

; A = base damage -> damage the player deals
p_atk_dmg:
    clc
    adc p_str
    bcc @c
    lda #255
@c:
    ldx p_weak
    beq @nw
    jsr x075
@nw:
    ldx e_vuln
    beq @nv
    jsr x150
@nv:
    rts

; A = base damage -> damage the enemy deals
e_atk_dmg:
    clc
    adc e_str
    bcc @c
    lda #255
@c:
    ldx e_weak
    beq @nw
    jsr x075
@nw:
    ldx p_vuln
    beq @nv
    jsr x150
@nv:
    rts

hit_enemy:
    sta tmp0
    lda e_block
    cmp tmp0
    bcc @pierce
    sbc tmp0
    sta e_block
    jmp @fx
@pierce:
    lda tmp0
    sec
    sbc e_block
    sta tmp0
    lda #0
    sta e_block
    lda e_hp
    sec
    sbc tmp0
    bcs @ok
    lda #0
@ok:
    sta e_hp
@fx:
    lda #$30
    jsr fill_enemy_pal
    lda #6
    sta e_flash
    rts

hit_player:
    sta tmp0
    lda p_block
    cmp tmp0
    bcc @pierce
    sbc tmp0
    sta p_block
    jmp @fx
@pierce:
    lda tmp0
    sec
    sbc p_block
    sta tmp0
    lda #0
    sta p_block
    lda p_hp
    sec
    sbc tmp0
    bcs @ok
    lda #0
@ok:
    sta p_hp
@fx:
    lda #$16
    jsr fill_player_pal
    lda #6
    sta p_flash
    rts

end_turn:
    ldx #0
@d:
    cpx hand_n
    bcs @dd
    lda hand,x
    jsr discard
    inx
    bne @d
@dd:
    lda #0
    sta hand_n
    lda p_metal
    jsr add_block
    lda p_weak
    beq @nw
    dec p_weak
@nw:
    lda p_vuln
    beq @nv
    dec p_vuln
@nv:
    jsr draw_status
    jsr draw_piles
    lda #0
    jsr draw_hand_from
    lda #15
    jmp delay

enemy_turn:
    lda #0
    sta e_block
    ldx e_move
    lda mv_blk,x
    clc
    adc e_block
    sta e_block
    lda mv_str,x
    clc
    adc e_str
    sta e_str
    lda mv_hits,x
    sta hits
    lda mv_dmg,x
    beq @natk
@atk:
    ldx e_move
    lda mv_dmg,x
    jsr e_atk_dmg
    jsr hit_player
    jsr draw_status
    lda p_hp
    beq @dead
    dec hits
    beq @natk
    lda #10
    jsr delay
    jmp @atk
@natk:
    ldx e_move
    lda mv_weak,x
    clc
    adc p_weak
    sta p_weak
    lda mv_vuln,x
    clc
    adc p_vuln
    sta p_vuln
    lda e_weak
    beq @nw
    dec e_weak
@nw:
    lda e_vuln
    beq @nv
    dec e_vuln
@nv:
    inc e_movei
    jsr draw_status
    lda #20
    jmp delay
@dead:
    rts

; ---- combat display
; rows 10-13: player on the left, enemy on the right
draw_status:
    ; row 10: hp | name
    jsr lb_clear
    lda #1
    sta lb_pos
    lda #T_HEART
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda p_hp
    ldx p_maxhp
    jsr lb_frac
    lda #19
    sta lb_pos
    ldx e_id
    lda en_name_lo,x
    sta ptr0
    lda en_name_hi,x
    sta ptr0+1
    jsr lb_str
    lda #10
    jsr put_row
    ; row 11: block | hp
    jsr lb_clear
    lda #1
    sta lb_pos
    lda #T_SHIELD
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda p_block
    jsr lb_num
    lda #19
    sta lb_pos
    lda #T_HEART
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda e_hp
    ldx e_maxhp
    jsr lb_frac
    lda #11
    jsr put_row
    ; row 12: energy | block
    jsr lb_clear
    lda #1
    sta lb_pos
    lda #T_ENERGY
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda energy
    ldx #3
    jsr lb_frac
    lda #19
    sta lb_pos
    lda #T_SHIELD
    jsr lb_ch
    lda #' '
    jsr lb_ch
    lda e_block
    jsr lb_num
    lda #12
    jsr put_row
    ; row 13: statuses
    jsr lb_clear
    lda #1
    sta lb_pos
    lda p_str
    ldx p_weak
    ldy p_vuln
    jsr lb_statuses
    lda #19
    sta lb_pos
    lda e_str
    ldx e_weak
    ldy e_vuln
    jsr lb_statuses
    lda #13
put_row:
    ldx #0
    ldy #32
    jmp lb_put

; A=str X=weak Y=vuln -> "STR2 WK1 VU1"
lb_statuses:
    sta tmp0
    stx tmp1
    sty tmp2
    lda tmp0
    beq @ns
    ldx #<s_str
    ldy #>s_str
    jsr lb_strxy
    lda tmp0
    jsr lb_num
    lda #' '
    jsr lb_ch
@ns:
    lda tmp1
    beq @nw
    ldx #<s_wk
    ldy #>s_wk
    jsr lb_strxy
    lda tmp1
    jsr lb_num
    lda #' '
    jsr lb_ch
@nw:
    lda tmp2
    beq @nv
    ldx #<s_vu
    ldy #>s_vu
    jsr lb_strxy
    lda tmp2
    jsr lb_num
@nv:
    rts

s_str: .byte "STR", 0
s_wk:  .byte "WK", 0
s_vu:  .byte "VU", 0

; rows 5-6, columns 10-18: what the enemy will do
draw_intent:
    lda #0
    sta iw
    jsr lb_clear
    lda #10
    sta lb_pos
    ldx e_move
    lda mv_dmg,x
    beq @a
    jsr iw_begin
    ldx #<s_atk
    ldy #>s_atk
    jsr lb_strxy
    ldx e_move
    lda mv_dmg,x
    jsr e_atk_dmg
    jsr lb_num
    ldx e_move
    lda mv_hits,x
    cmp #2
    bcc @one
    lda #'X'
    jsr lb_ch
    ldx e_move
    lda mv_hits,x
    jsr lb_num
@one:
    jsr iw_end
@a:
    ldx e_move
    lda mv_blk,x
    beq @b
    jsr iw_begin
    ldx #<s_block
    ldy #>s_block
    jsr lb_strxy
    jsr iw_end
@b:
    ldx e_move
    lda mv_str,x
    beq @c
    jsr iw_begin
    ldx #<s_buff
    ldy #>s_buff
    jsr lb_strxy
    jsr iw_end
@c:
    ldx e_move
    lda mv_weak,x
    ora mv_vuln,x
    beq @d
    jsr iw_begin
    ldx #<s_debuff
    ldy #>s_debuff
    jsr lb_strxy
    jsr iw_end
@d:
    lda iw
    bne @row6
    lda #5
    ldx #10
    ldy #9
    jsr lb_put
@row6:
    lda #6
    ldx #10
    ldy #9
    jmp lb_put

iw_begin:
    lda iw
    beq @first
    lda #'+'
    jmp lb_ch
@first:
    rts

iw_end:
    lda iw
    bne @second
    lda #5
    ldx #10
    ldy #9
    jsr lb_put
    jsr lb_clear
    lda #10
    sta lb_pos
@second:
    inc iw
    rts

s_atk:    .byte "ATK ", 0
s_block:  .byte "BLOCK", 0
s_buff:   .byte "BUFF", 0
s_debuff: .byte "DEBUFF", 0

; row 28: pile sizes
draw_piles:
    jsr lb_clear
    lda #1
    sta lb_pos
    ldx #<s_drawp
    ldy #>s_drawp
    jsr lb_strxy
    lda draw_n
    jsr lb_num
    lda #10
    sta lb_pos
    ldx #<s_discp
    ldy #>s_discp
    jsr lb_strxy
    lda disc_n
    jsr lb_num
    lda #28
    ldx #0
    ldy #21
    jmp lb_put

s_drawp: .byte "DRAW ", 0
s_discp: .byte "DISCARD ", 0

; redraw hand slots A..6 and the hand's colours
draw_hand_from:
    sta loop_i
@l:
    lda loop_i
    asl a
    adc #HAND_ROW
    pha
    ldx loop_i
    lda #$FF
    cpx hand_n
    bcs @e
    lda hand,x
@e:
    tax
    pla
    jsr draw_card_row
    inc loop_i
    lda loop_i
    cmp #HAND_MAX
    bcc @l
; attribute rows 3-6 (tile rows 12-27): two hand slots each
hand_attr:
    ldx #3
@r:
    stx loop_j
    txa
    asl a
    sec
    sbc #7                  ; top slot = 2R-7
    jsr slot_pal
    sta tmp0
    asl a
    asl a
    ora tmp0
    sta tmp0
    lda loop_j
    asl a
    sec
    sbc #6                  ; bottom slot
    jsr slot_pal
    sta tmp1
    asl a
    asl a
    ora tmp1
    asl a
    asl a
    asl a
    asl a
    ora tmp0
    pha
    lda loop_j
    asl a
    asl a
    asl a
    tax
    pla
    ldy #8
@b:
    sta ATTRBUF,x
    inx
    dey
    bne @b
    ldx loop_j
    inx
    cpx #7
    bcc @r
    lda #$23
    sta vaddr+1
    lda #$D8
    sta vaddr
    lda #32
    jsr vb_open
    ldy #0
@c:
    lda ATTRBUF+24,y
    sta VBUF,x
    inx
    iny
    cpy #32
    bne @c
    jmp vb_close

; A = hand slot (may be out of range) -> palette
slot_pal:
    cmp hand_n
    bcs @none               ; also catches negative slots
    tax
    lda hand,x
    tax
    lda card_type,x
    tax
    lda type_pal,x
    rts
@none:
    lda #0
    rts

; ============================================================================
; data
; ============================================================================
pal_main:
    .byte $0F, $30, $10, $16,  $0F, $26, $16, $30,  $0F, $21, $11, $30,  $0F, $28, $18, $38
    .byte $0F, $30, $28, $16,  $0F, $37, $16, $30,  $0F, $30, $30, $30,  $0F, $30, $30, $30
pal_title:
    .byte $0F, $30, $10, $16,  $0F, $07, $00, $17,  $0F, $21, $11, $30,  $0F, $06, $18, $28
    .byte $0F, $30, $28, $16,  $0F, $37, $16, $30,  $0F, $30, $30, $30,  $0F, $30, $30, $30

code_end:

.include "build/data.s"

data_end:
.assert data_end <= $FFFA, "PRG is full"

.org $FFFA
    .word nmi, reset, irq
