/* Black Book GBA test ROM. Written for this project; MIT licence. Draws a key tester, beeps, counts boots in SRAM. */
typedef unsigned short u16; typedef unsigned int u32; typedef volatile unsigned char vu8; typedef volatile unsigned short vu16;
#define REG(a) (*(vu16*)(a))
#define VRAM ((vu16*)0x06000000)
#define SRAM ((vu8*)0x0E000000)
static inline u16 rgb(int r,int g,int b){return (u16)(r|(g<<5)|(b<<10));}
static void rect(int x,int y,int w,int h,u16 c){for(int j=y;j<y+h;j++){vu16*p=VRAM+j*240+x;for(int i=0;i<w;i++)p[i]=c;}}
int main(void){
  REG(0x04000000)=0x0403;               /* mode 3, BG2 */
  REG(0x04000084)=0x0080;               /* sound on */
  REG(0x04000080)=0x1177;               /* PSG volume, ch1 both sides */
  REG(0x04000082)=0x0002;               /* PSG 100% */
  REG(0x04000060)=0; REG(0x04000062)=0xF780; REG(0x04000064)=0x8000|1750; /* ch1: 440 Hz square, full volume, no decay */
  int boots=SRAM[0]; if(SRAM[1]!=0xB7){boots=0;SRAM[1]=0xB7;} boots=(boots+1)&0xFF; SRAM[0]=(unsigned char)boots;
  unsigned frame=0; u16 prev=0x3FF;
  rect(0,0,240,160,rgb(4,4,6));
  for(int i=0;i<(boots>20?20:boots);i++) rect(8+i*11,10,8,10,rgb(31,31,31));
  for(;;){
    while(REG(0x04000006)>=160){} while(REG(0x04000006)<160){}
    u16 k=(~REG(0x04000130))&0x3FF; /* bits: A B Sel Start R L U D R L */
    if(k!=prev){ if(k) { REG(0x04000064)=0x8000|(1750+ (k&0xFF)*8); } prev=k; }
    rect(((frame+119)*2)%240,0,8,6,rgb(4,4,6));
    /* moving bar proves video is live */
    rect((frame*2)%240,0,8,6,rgb(31,22,0));
    /* boot counter: one bar per boot (up to 20) */
    /* d-pad */
    rect(40,60,20,20,(k&0x40)?rgb(31,22,0):rgb(10,10,12)); rect(40,100,20,20,(k&0x80)?rgb(31,22,0):rgb(10,10,12));
    rect(20,80,20,20,(k&0x20)?rgb(31,22,0):rgb(10,10,12)); rect(60,80,20,20,(k&0x10)?rgb(31,22,0):rgb(10,10,12));
    /* A B */
    rect(190,70,22,22,(k&0x01)?rgb(0,31,8):rgb(10,10,12)); rect(160,90,22,22,(k&0x02)?rgb(31,8,0):rgb(10,10,12));
    /* L R */
    rect(0,30,40,10,(k&0x200)?rgb(20,12,31):rgb(10,10,12)); rect(200,30,40,10,(k&0x100)?rgb(20,12,31):rgb(10,10,12));
    /* Select Start */
    rect(90,135,24,8,(k&0x04)?rgb(31,31,31):rgb(10,10,12)); rect(126,135,24,8,(k&0x08)?rgb(31,31,31):rgb(10,10,12));
    frame++;
  }
}
